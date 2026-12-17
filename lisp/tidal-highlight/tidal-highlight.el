;;; tidal-highlight.el --- Highlight playing TidalCycles events -*- lexical-binding: t; -*-

;; Copyright (C) 2026 E. Arda
;; Author: E. Arda
;; Version: 0.1.0
;; Package-Requires: ((emacs "27.1") (tidal "0"))
;; Keywords: multimedia, languages
;; SPDX-License-Identifier: MIT

;;; Commentary:
;; Enable with (add-hook 'tidal-mode-hook #'tidal-highlight-mode).
;; Configure a Tidal OSCContext target as shown in BootTidal.hs.
;; See README.md for installation, controls and limitations.

;;; Code:

(require 'cl-lib)
(require 'pulse)
(require 'tidal)

(defgroup tidal-highlight nil
  "Visual feedback for TidalCycles."
  :group 'multimedia)

(defface tidal-highlight-event
  '((t (:inherit highlight :weight bold)))
  "Face of the currently playing event."
  :group 'tidal-highlight)

(defvar tidal-highlight-process nil)
(defvar tidal-highlight--buffer nil)

(defun tidal-highlight--align4 (n)
  (* 4 (/ (+ n 3) 4)))

(defun tidal-highlight--read-string (data pos)
  (let ((end (cl-position 0 data :start pos)))
    (when end
      (cons (substring data pos end)
            (tidal-highlight--align4 (1+ end))))))

(defun tidal-highlight--read-int32 (data pos)
  (let ((b0 (aref data pos))
        (b1 (aref data (+ pos 1)))
        (b2 (aref data (+ pos 2)))
        (b3 (aref data (+ pos 3))))
    (let ((val (logior (ash b0 24) (ash b1 16) (ash b2 8) b3)))
      (if (> val #x7fffffff) (- val #x100000000) val))))

(defun tidal-highlight--read-float32 (data pos)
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

(defun tidal-highlight--parse-packet (data pos len &optional timestamp)
  (let ((head (tidal-highlight--read-string data pos)))
    (when head
      (let ((addr (car head))
            (next-pos (cdr head)))
        (if (string= addr "#bundle")
            ;; OSC bundle time is an unsigned NTP seconds/fraction pair.
            (let ((p (+ next-pos 8))
                  (stamp (+ (- (logand #xffffffff (tidal-highlight--read-int32 data next-pos))
                               2208988800)
                            (/ (logand #xffffffff (tidal-highlight--read-int32 data (+ next-pos 4)))
                               4294967296.0))))
              (while (< p len)
                (let ((elem-size (tidal-highlight--read-int32 data p)))
                  (setq p (+ p 4))
                  (unless (and (> elem-size 0) (<= (+ p elem-size) len))
                    (error "Invalid OSC element size"))
                  (tidal-highlight--parse-packet data p (+ p elem-size) stamp)
                  (setq p (+ p elem-size)))))
          (when (string= addr "/editor/highlights")
            (let* ((tags-cell (tidal-highlight--read-string data next-pos))
                   (tags (substring (car tags-cell) 1))
                   (p (cdr tags-cell))
                   (args nil))
              (dotimes (i (length tags))
                (let ((tag (aref tags i)))
                  (cond
                   ((eq tag ?s)
                    (let ((s (tidal-highlight--read-string data p)))
                      (push (car s) args)
                      (setq p (cdr s))))
                   ((eq tag ?i)
                    (push (tidal-highlight--read-int32 data p) args)
                    (setq p (+ p 4)))
                   ((eq tag ?f)
                    (push (tidal-highlight--read-float32 data p) args)
                    (setq p (+ p 4))))))
              (setq args (nreverse args))
              (when (>= (length args) 7)
                ;; Tidal 1.10.1 sends stream, microseconds, cycle,
                ;; then one-based start and stop coordinates.
                (let ((delay (and timestamp (> timestamp 0)
                                  (- timestamp (float-time))))
                      (event (list (/ (nth 1 args) 1000000.0)
                                   (nth 3 args) (nth 4 args)
                                   (nth 5 args) (nth 6 args))))
                  (tidal-highlight--dispatch delay event))))))))))

(defvar-local tidal-highlight--anchors nil)
(defvar tidal-highlight--next-id 0)
(cl-defstruct tidal-highlight--source marker channel timers overlays)

(defun tidal-highlight--retire (id source)
  (remhash id tidal-highlight--anchors)
  (mapc #'cancel-timer (tidal-highlight--source-timers source))
  (mapc #'delete-overlay (tidal-highlight--source-overlays source))
  (set-marker (tidal-highlight--source-marker source) nil))

(defun tidal-highlight--clear (&optional channel)
  "Cancel pending and visible flashes for CHANNEL, or all channels."
  (when (buffer-live-p tidal-highlight--buffer)
    (with-current-buffer tidal-highlight--buffer
      (when tidal-highlight--anchors
        (maphash (lambda (id source)
                   (when (or (null channel)
                             (equal channel (tidal-highlight--source-channel source)))
                     (tidal-highlight--retire id source)))
                 tidal-highlight--anchors)))))

(defun tidal-highlight--sent (code)
  "Handle commands from both tidal-mode and the custom hush binding."
  (save-match-data
    (let ((case-fold-search nil) (pos 0))
      (while (string-match
              "^[ \t]*\\(?:do[ \t]+\\)?\\(hush\\|\\(d[0-9]+\\)[ \t]*\\$?[ \t]*silence\\|mapM_[ \t]+(\\$ silence)[ \t]+\\[\\(d[0-9]+\\)\\]\\)[ \t]*\\(?:--.*\\)?$"
              code pos)
        (setq pos (match-end 0))
        (tidal-highlight--clear (or (match-string 2 code) (match-string 3 code)))))))

(advice-add 'tidal-send-string :after #'tidal-highlight--sent)

(defun tidal-highlight--later (source delay callback)
  (let (timer)
    (setq timer
          (run-at-time delay nil
                       (lambda ()
                         (setf (tidal-highlight--source-timers source)
                               (delq timer (tidal-highlight--source-timers source)))
                         (funcall callback))))
    (push timer (tidal-highlight--source-timers source))))

(defun tidal-highlight--dispatch (delay event)
  (when (and (buffer-live-p tidal-highlight--buffer)
             (or (null delay) (<= -0.15 delay 60)))
    (with-current-buffer tidal-highlight--buffer
      (let ((source (and tidal-highlight--anchors
                         (gethash (nth 2 event) tidal-highlight--anchors))))
        (when source
          (if (and delay (> delay 0))
              (let ((deadline (+ (float-time) delay 0.15)))
                (tidal-highlight--later
                 source delay (lambda ()
                                (when (< (float-time) deadline)
                                  (apply #'tidal-highlight--flash event)))))
            (apply #'tidal-highlight--flash event)))))))

(defun tidal-highlight--anchor (pos channel)
  "Use a fresh OSC row after silence so late packets cannot replay."
  (unless tidal-highlight--anchors
    (setq tidal-highlight--anchors (make-hash-table :test 'eql)))
  (let (existing)
    (maphash (lambda (id source)
               (let ((marker (tidal-highlight--source-marker source)))
                 (cond ((not (eq (char-after marker) ?\"))
                        (tidal-highlight--retire id source))
                       ((= marker pos)
                        (if (equal channel (tidal-highlight--source-channel source))
                            (setq existing id)
                          (tidal-highlight--retire id source))))))
             tidal-highlight--anchors)
    (or existing
        (let ((id (cl-incf tidal-highlight--next-id)))
          (puthash id (make-tidal-highlight--source
                       :marker (copy-marker pos t) :channel channel)
                   tidal-highlight--anchors)
          id))))

(defun tidal-highlight--flash (duration start-col start-row stop-col stop-row)
  (when (buffer-live-p tidal-highlight--buffer)
    (with-current-buffer tidal-highlight--buffer
      (let* ((source (and tidal-highlight--anchors
                          (gethash start-row tidal-highlight--anchors)))
             (anchor (and source (tidal-highlight--source-marker source))))
        (when (and anchor (= start-row stop-row)
                   (eq (char-after anchor) ?\")
                   (< 0 start-col stop-col)
                   (<= (+ anchor stop-col) (point-max)))
          (let ((ov (make-overlay (+ anchor start-col) (+ anchor stop-col)
                                  nil t nil)))
            (overlay-put ov 'face 'tidal-highlight-event)
            (push ov (tidal-highlight--source-overlays source))
            (tidal-highlight--later
             source (max 0.06 (min 1.0 duration))
             (lambda ()
               (delete-overlay ov)
               (setf (tidal-highlight--source-overlays source)
                     (delq ov (tidal-highlight--source-overlays source)))))))))))

(defun tidal-highlight-filter (_proc string)
  (let ((data string))
    (condition-case nil
        (tidal-highlight--parse-packet data 0 (length data))
      (error nil))))

(defun tidal-highlight-start ()
  "Start listening for local Tidal events."
  (interactive)
  (unless (process-live-p tidal-highlight-process)
    (setq tidal-highlight-process
          (make-network-process
           :name "tidal-highlight-highlight"
           :buffer nil
           :host "127.0.0.1"
           :service 6013
           :server t
           :type 'datagram
           :family 'ipv4
           :coding 'binary
           :filter #'tidal-highlight-filter))
    (message "Tidal OSC Highlight server listening on UDP 127.0.0.1:6013")))

(defun tidal-highlight-stop ()
  "Stop the shared Tidal listener."
  (interactive)
  (tidal-highlight--clear)
  (when (process-live-p tidal-highlight-process)
    (delete-process tidal-highlight-process)
    (setq tidal-highlight-process nil)
    (message "Tidal OSC Highlight server stopped")))

(defun tidal-highlight--inject (beg end)
  (unless (eq tidal-highlight--buffer (current-buffer))
    (tidal-highlight--clear)
    (setq tidal-highlight--buffer (current-buffer)))
  (let ((res "")
        (last-pos beg) channel)
    (save-excursion
      (goto-char beg)
      (while (re-search-forward "\"\\([^\"\\]\\|\\\\.\\)*\"" end t)
        (let* ((m-beg (match-beginning 0))
               (m-end (match-end 0))
               (str-val (match-string-no-properties 0))
               (prefix (buffer-substring-no-properties last-pos m-beg)))
          (let ((cursor 0))
            (while (string-match "^[ \t]*\\(?:do[ \t]+\\)?\\(d[0-9]+\\)\\b" prefix cursor)
              (setq channel (match-string 1 prefix)
                    cursor (match-end 0))))
          (setq res (concat res prefix
                            (format "(deltaContext 0 %d %s)"
                                    (1- (tidal-highlight--anchor m-beg channel))
                                    str-val)))
          (setq last-pos m-end)))
      (setq res (concat res (buffer-substring-no-properties last-pos end))))
    res))

(defun tidal-highlight-eval-region (beg end)
  "Evaluate the region between BEG and END with event highlighting."
  (interactive "r")
  (tidal-highlight-start)
  (let ((munged (tidal-highlight--inject beg end)))
    (tidal-send-string ":{\n")
    (tidal-send-string munged)
    (tidal-send-string "\n:}\n")))

(defun tidal-highlight-eval-block ()
  "Evaluate the current paragraph with event highlighting."
  (interactive)
  (save-mark-and-excursion
    (mark-paragraph)
    (let ((beg (region-beginning))
          (end (region-end)))
      (tidal-highlight-eval-region beg end)
      (pulse-momentary-highlight-region beg end))))

(defun tidal-highlight-eval-line ()
  "Evaluate the current line with event highlighting."
  (interactive)
  (tidal-highlight-eval-region (line-beginning-position) (line-end-position)))

(defvar tidal-highlight-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map [remap tidal-run-line] #'tidal-highlight-eval-line)
    (define-key map [remap tidal-run-multiple-lines] #'tidal-highlight-eval-block)
    map)
  "Command remappings for `tidal-highlight-mode'.")

(defun tidal-highlight--detach ()
  "Release the shared listener when the last buffer closes."
  (when (eq tidal-highlight--buffer (current-buffer))
    (tidal-highlight--clear)
    (setq tidal-highlight--buffer nil))
  (unless (cl-some (lambda (buf)
                     (and (not (eq buf (current-buffer)))
                          (buffer-local-value 'tidal-highlight-mode buf)))
                   (buffer-list))
    (tidal-highlight-stop)))

;;;###autoload
(define-minor-mode tidal-highlight-mode
  "Evaluate Tidal patterns with timed event highlighting."
  :lighter " TH"
  :keymap tidal-highlight-mode-map
  (if tidal-highlight-mode
      (add-hook 'change-major-mode-hook #'tidal-highlight--detach nil t)
    (remove-hook 'change-major-mode-hook #'tidal-highlight--detach t)
    (tidal-highlight--detach))
  (if tidal-highlight-mode
      (add-hook 'kill-buffer-hook #'tidal-highlight--detach nil t)
    (remove-hook 'kill-buffer-hook #'tidal-highlight--detach t)))

(provide 'tidal-highlight)
;;; tidal-highlight.el ends here
