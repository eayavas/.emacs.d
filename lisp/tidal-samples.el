;;; tidal-samples.el --- Browse SuperDirt buffers -*- lexical-binding: t; -*-
(require 'cl-lib)
(require 'tabulated-list)
(require 'subr-x)
(declare-function sclang-eval-string "sclang-interp" (string &optional print-p))

(defvar-local tidal-samples--rows nil)
(defvar-local tidal-samples--target nil)
(defvar-local tidal-samples--window nil)
(defvar-local tidal-samples--player nil)

(defun tidal-samples--read ()
  "Request a snapshot from the existing scel session."
  (unless (fboundp 'sclang-eval-string)
    (user-error "Önce Emacs içinde SuperDirt'i başlat"))
  (let ((file (make-temp-file "tidal-samples-"))
        (limit (+ (float-time) 2)))
    (unwind-protect
        (with-temp-buffer
          (unless (sclang-eval-string
                   (format "(
var d = ~dirt ? SuperDirt.default;
File.use(%s, \"w\", { |f|
  if(d.notNil and: { d.server.serverRunning }, {
    d.buffers.keysValuesDo { |name, list|
      list.do { |buf, i|
        f.write(name.asString ++ \":\" ++ i.asString ++ Char.tab ++ (buf.path ? \"\") ++ Char.nl);
      };
    };
  });
  f.write(\"DONE\");
});
)" (prin1-to-string file)))
            (user-error "Emacs sclang bağlantısı hazır değil"))
          (while (progn
                   (erase-buffer)
                   (insert-file-contents file)
                   (goto-char (point-max))
                   (not (looking-back "^DONE" (line-beginning-position))))
            (when (> (float-time) limit)
              (user-error "SuperDirt yanıt vermedi. Sclang post penceresini kontrol et"))
            (accept-process-output nil 0.03))
          (goto-char (point-min))
          (let (rows)
            (while (re-search-forward "^\\([^\t\n]+\\)\t\\(.*\\)$" nil t)
              (let ((id (match-string 1)) (path (match-string 2)))
                (push (list id (vector id (file-name-nondirectory path)) path) rows)))
            (unless rows (user-error "Yüklü sample bulunamadı. ~dirt ve sunucuyu kontrol et"))
            (sort rows (lambda (a b) (string-version-lessp (car a) (car b))))))
      (delete-file file))))

(defun tidal-samples--filter (query)
  (interactive "sSample veya dosya adı (boş = tümü) › ")
  (let ((case-fold-search t) (pattern (regexp-quote query)))
    (setq tabulated-list-entries
          (cl-loop for (id cols _) in tidal-samples--rows
                   when (or (string-match-p pattern id)
                            (string-match-p pattern (aref cols 1)))
                   collect (list id cols)))
    (setq mode-name (format "Samples %d/%d  %s" (length tabulated-list-entries)
                            (length tidal-samples--rows) query))
    (tabulated-list-print)
    (goto-char (point-min))))

(defun tidal-samples--refresh ()
  (interactive)
  (setq tidal-samples--rows (tidal-samples--read))
  (tidal-samples--filter ""))

(defun tidal-samples--stop ()
  (when (and tidal-samples--player (process-live-p tidal-samples--player))
    (delete-process tidal-samples--player)))

(defun tidal-samples--preview ()
  (interactive)
  (let* ((id (tabulated-list-get-id))
         (path (nth 2 (assoc id tidal-samples--rows))))
    (cond
     ((and tidal-samples--player (process-live-p tidal-samples--player)
           (equal path (car (last (process-command tidal-samples--player)))))
      (tidal-samples--stop))
     ((or (not path) (not (file-regular-p path)))
      (user-error "Önizleme için ses dosyası bulunamadı"))
     (t
      (tidal-samples--stop)
      (setq tidal-samples--player
            (make-process :name "sample-preview" :noquery t
                          :command (list "afplay" "-v" "0.4" path)))))))

(defun tidal-samples--quit ()
  (interactive)
  (let ((win tidal-samples--window))
    (quit-window t)
    (when (window-live-p win) (select-window win))))

(defun tidal-samples--insert ()
  (interactive)
  (let ((id (tabulated-list-get-id)) (target tidal-samples--target))
    (unless id (user-error "Bir sample seç"))
    (unless (marker-buffer target) (user-error "Tidal buffer'ı kapatılmış"))
    (with-current-buffer (marker-buffer target)
      (goto-char target)
      (insert id))
    (tidal-samples--quit)))

(define-derived-mode tidal-samples-mode tabulated-list-mode "Samples"
  (setq tabulated-list-format [("Tidal" 24 nil) ("Dosya" 40 nil)]
        tabulated-list-padding 1)
  (setq-local header-line-format
              "  / Ara    j/k Gez    SPC Dinle/Durdur    RET Ekle    g Yenile    q Kapat")
  (add-hook 'kill-buffer-hook #'tidal-samples--stop nil t))

(dolist (pair '(("/" . tidal-samples--filter) ("g" . tidal-samples--refresh)
                ("j" . next-line) ("k" . previous-line)
                ("SPC" . tidal-samples--preview) ("RET" . tidal-samples--insert)
                ("q" . tidal-samples--quit)))
  (define-key tidal-samples-mode-map (kbd (car pair)) (cdr pair)))
(with-eval-after-load 'evil
  (evil-set-initial-state 'tidal-samples-mode 'emacs))

(defun tidal-samples ()
  "Browse current SuperDirt samples and insert a Tidal token at point."
  (interactive)
  (let ((rows (tidal-samples--read)) (target (point-marker))
        (win (selected-window)) (buf (get-buffer-create "*SuperDirt Samples*")))
    (with-current-buffer buf
      (tidal-samples--stop)
      (tidal-samples-mode)
      (setq tidal-samples--rows rows tidal-samples--target target tidal-samples--window win)
      (tidal-samples--filter ""))
    (select-window (display-buffer-in-side-window
                    buf '((side . bottom) (window-height . 0.34))))))

(provide 'tidal-samples)
