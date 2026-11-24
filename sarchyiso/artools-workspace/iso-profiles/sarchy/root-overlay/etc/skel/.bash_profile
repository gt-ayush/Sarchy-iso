# Auto-start graphical session on tty1 if SDDM is not running
if [ -z "$DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
    startx
fi
