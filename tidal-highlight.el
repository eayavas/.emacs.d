(require 'cl-lib)
(require 'tidal)

(defface tidal-event-highlight-face
  '((t (:background "#ff0055" :foreground "#ffffff" :weight bold)))
  "Face used to highlight active TidalCycles mini-notation events.")

(defvar tidal-highlight-process nil)
(defvar tidal-active-buffer nil)

(defun tidal-osc--align4 (n)
  (* 4 (/ (+ n 3) 4)))

(defun tidal-osc--read-string (data pos)
  (let ((end (cl-position 0 data :start pos)))
    (when end
      (cons (substring data pos end)
            (tidal-osc--align4 (1+ end))))))

(defun tidal-osc--read-int32 (data pos)
  (let ((b0 (aref data pos))
        (b1 (aref data (+ pos 1)))
        (b2 (aref data (+ pos 2)))
        (b3 (aref data (+ pos 3))))
    (let ((val (logior (ash b0 24) (ash b1 16) (ash b2 8) b3)))
      (if (> val #x7fffffff) (- val #x100000000) val))))

(defun tidal-osc--read-float32 (data pos)
  (let* ((bits (logior (ash (aref data pos) 24)
                       (ash (aref data (+ pos 1)) 16)
                       (ash (aref data (+ pos 2)) 8)
                       (aref data (+ pos 3))))
         (sign (if (zerop (logand bits #x80000000)) 1.0 -1.0))
         (exp (logand (ash bits -23) #xff))
         (mant (logand bits #x7fffff)))
    (if (and (zerop exp) (zerop mant))
        0.0
      (* sign (expt 2.0 (- exp 127))
         (+ 1.0 (/ (float mant) #x800000))))))

(defun tidal-osc--parse-packet (data pos len)
  (let ((head (tidal-osc--read-string data pos)))
    (when head
      (let ((addr (car head))
            (next-pos (cdr head)))
        (if (string= addr "#bundle")
            (let ((p (+ next-pos 8)))
              (while (< p len)
                (let ((elem-size (tidal-osc--read-int32 data p)))
                  (setq p (+ p 4))
                  (when (and (> elem-size 0) (<= (+ p elem-size) len))
                    (tidal-osc--parse-packet data p (+ p elem-size)))
                  (setq p (+ p elem-size)))))
          (when (string= addr "/editor/highlights")
            (let* ((tags-cell (tidal-osc--read-string data next-pos))
                   (tags (substring (car tags-cell) 1))
                   (p (cdr tags-cell))
                   (args nil))
              (dotimes (i (length tags))
                (let ((tag (aref tags i)))
                  (cond
                   ((eq tag ?s)
                    (let ((s (tidal-osc--read-string data p)))
                      (push (car s) args)
                      (setq p (cdr s))))
                   ((eq tag ?i)
                    (push (tidal-osc--read-int32 data p) args)
                    (setq p (+ p 4)))
                   ((eq tag ?f)
                    (push (tidal-osc--read-float32 data p) args)
                    (setq p (+ p 4))))))
              (setq args (nreverse args))
              ;; Args: (streamId cycle dur startCol startRow stopCol stopRow)
              (when (>= (length args) 7)
                (tidal-flash-region (nth 2 args)
                                    (nth 3 args) (nth 4 args)
                                    (nth 5 args) (nth 6 args))))))))))

(defun tidal-flash-region (duration start-col start-row stop-col stop-row)
  (when (buffer-live-p tidal-active-buffer)
    (with-current-buffer tidal-active-buffer
      (save-excursion
        (goto-char (point-min))
        (forward-line (1- start-row))
        (let ((beg (+ (line-beginning-position) start-col)))
          (goto-char (point-min))
          (forward-line (1- stop-row))
          (let* ((end (+ (line-beginning-position) stop-col))
                 (ov (make-overlay beg end)))
            (overlay-put ov 'face 'tidal-event-highlight-face)
            (run-at-time (max 0.06 (min 1.0 duration)) nil
                         #'delete-overlay ov)))))))

(defun tidal-osc-filter (_proc string)
  (let ((data (encode-coding-string string 'raw-text)))
    (condition-case nil
        (tidal-osc--parse-packet data 0 (length data))
      (error nil))))

(defun tidal-start-highlight-server ()
  (interactive)
  (when tidal-highlight-process
    (delete-process tidal-highlight-process))
  (setq tidal-highlight-process
        (make-network-process
         :name "tidal-osc-highlight"
         :buffer nil
         :host "127.0.0.1"
         :service 6013
         :type 'datagram
         :family 'ipv4
         :coding 'raw-text-unix
         :filter #'tidal-osc-filter))
  (message "Tidal OSC Highlight server listening on UDP 127.0.0.1:6013"))

(defun tidal-inject-delta-context (beg end)
  "Return buffer text between BEG and END with strings wrapped in deltaContext."
  (setq tidal-active-buffer (current-buffer))
  (let ((res "")
        (last-pos beg))
    (save-excursion
      (goto-char beg)
      (while (re-search-forward "\"\\([^\"\\]\\|\\\\.\\)*\"" end t)
        (let* ((m-beg (match-beginning 0))
               (m-end (match-end 0))
               (str-val (match-string-no-properties 0))
               (row (line-number-at-pos m-beg))
               (col (save-excursion (goto-char m-beg) (1+ (current-column)))))
          (setq res (concat res
                            (buffer-substring-no-properties last-pos m-beg)
                            (format "(deltaContext %d %d %s)" col row str-val)))
          (setq last-pos m-end)))
      (setq res (concat res (buffer-substring-no-properties last-pos end))))
    res))

(defun tidal-run-region-highlighted (beg end)
  (let* ((munged (tidal-inject-delta-context beg end))
         (escaped (replace-regexp-in-string "\n" "\n" munged)))
    (tidal-send-string ":{\n")
    (tidal-send-string escaped)
    (tidal-send-string "\n:}\n")))

(defun tidal-eval-multiple-lines-highlighted ()
  (interactive)
  (save-excursion
    (mark-paragraph)
    (tidal-run-region-highlighted (region-beginning) (region-end))
    (deactivate-mark)))

(defun tidal-eval-line-highlighted ()
  (interactive)
  (tidal-run-region-highlighted (line-beginning-position) (line-end-position)))

;; Override default C-c C-c and C-c C-e bindings in tidal-mode
(with-eval-after-load 'tidal
  (define-key tidal-mode-map (kbd "C-c C-c") #'tidal-eval-line-highlighted)
  (define-key tidal-mode-map (kbd "C-c C-e") #'tidal-eval-multiple-lines-highlighted)
  (define-key tidal-mode-map (kbd "C-<return>") #'tidal-eval-multiple-lines-highlighted))

(provide 'tidal-highlight)
