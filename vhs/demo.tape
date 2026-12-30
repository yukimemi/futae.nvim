Output demo.gif
Set Shell "bash"
Set FontSize 22
Set FontFamily "PlemolJP Console NF"
Set Width 1100
Set Height 640
Set Padding 16
Set TypingSpeed 70ms
Set Theme "Catppuccin Mocha"

Hide
Type "nvim -u /repo/vhs/init.lua -i NONE"
Enter
Wait+Screen /futae\.nvim/
Show
Sleep 1s

# Open a file from the tree.
Type ":FutaeToggle"
Sleep 300ms
Enter
Wait+Screen /:FutaeToggle  the tree/
Sleep 1s
Type "gg"
Sleep 400ms
Type "j"
Sleep 400ms
Type "l"
Wait+Screen /l  open a directory/
Sleep 700ms
Type "j"
Sleep 500ms
Enter
Wait+Screen /Enter  open a file/
Sleep 1200ms

# Rename it: the buffer follows. Undo brings both back.
Ctrl+w
Type "h"
Sleep 500ms
Type "cw"
Sleep 500ms
Ctrl+u
Type "reader.lua"
Sleep 400ms
Enter
Wait+Screen /cw  rename, and the buffer follows/
Sleep 2s
Type "u"
Wait+Screen /u  undo the rename/
Sleep 1500ms

# Copy two marked files into another directory.
Type "ggjj"
Sleep 500ms
Space
Sleep 400ms
Space
Sleep 500ms
Type "yy"
Sleep 500ms
Type "gg"
Sleep 400ms
Type "l"
Wait+Screen /Space yy  mark and copy/
Sleep 500ms
Type "p"
Wait+Screen /p  paste into the open directory/
Sleep 1800ms

# Trash and undo.
Type "G"
Sleep 500ms
Type "D"
Sleep 1s
Type "y"
Wait+Screen /D  move to the trash/
Sleep 1500ms
Type "u"
Wait+Screen /u  undo/
Sleep 2500ms
Hide
Type ":qa!"
Enter
