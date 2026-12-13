#!/data/data/com.termux/files/usr/bin/bash
# claude-code-android migration: pinned v2.x  ->  current auto-updating architecture
#
# For installs made before the native Termux path: the npm package
# @anthropic-ai/claude-code, including the 2.1.112 pin (install-pinned.sh) that
# was the workaround when 2.1.113 and later shipped only a glibc native binary.
# This moves you to the current auto-updating architecture (patched native
# linux-arm64 binary + auto-updating wrapper) WITHOUT losing your work. If you
# already use this repo's native launcher, re-run install.sh instead.
#
# Preserved untouched: your chats/sessions, OAuth login, settings.json,
# and any custom agents/hooks/skills/CLAUDE.md under ~/.claude.
#
# Safety:
#   - A full backup of ~/.claude, ~/.claude.json, and ~/.bashrc is taken
#     BEFORE anything destructive, with a restore.sh you can run to undo.
#   - The new binary is downloaded, checksum-verified, and patched BEFORE the
#     old install is removed, so a failure leaves your old install usable.
#   - Run this only when NO claude session is active.
#
# Fresh installs should use install.sh instead, not this script.
#
# SYNC NOTE: the shared native-runtime functions, the questions and endings,
# the release resolve, download, checksum and patchelf, and the emitted wrapper
# below are kept byte-identical to install.sh. If you change one, change both. This is enforced, not just documented: the sections are
# wrapped in matching "# SYNC:BEGIN <name>" / "# SYNC:END <name>" markers, and
# scripts/check-sync.sh diffs them and fails if they drift (wired into CI).
#
# Tracking the upstream issue this works around:
#   https://github.com/anthropics/claude-code/issues/50270

set -euo pipefail

# claude-code-android release; must match VERSION (checked by scripts/check-metadata.sh).
CCA_VERSION="3.0.0"

info(){ printf '\033[0;36m[info]\033[0m  %s\n' "$1"; }
ok(){   printf '\033[0;32m[ok]\033[0m    %s\n' "$1"; }
warn(){ printf '\033[0;33m[warn]\033[0m  %s\n' "$1" >&2; }
fail(){
  printf '\033[0;31m[fail]\033[0m  %s\n' "$1" >&2
  if [ -n "${BACKUP_DIR:-}" ] && [ -f "$BACKUP_DIR/restore.sh" ]; then
    printf '        Your data backup is at: %s\n' "$BACKUP_DIR" >&2
    printf '        Restore it with:        bash %s/restore.sh\n' "$BACKUP_DIR" >&2
  fi
  exit 1
}

info "claude-code-android v$CCA_VERSION"

BACKUP_DIR=""
on_err(){
  ec=$?
  printf '\033[0;31m[fail]\033[0m  migration stopped (exit %s).\n' "$ec" >&2
  if [ -n "$BACKUP_DIR" ] && [ -f "$BACKUP_DIR/restore.sh" ]; then
    printf '        Your data backup is at: %s\n' "$BACKUP_DIR" >&2
    printf '        Restore it with:        bash %s/restore.sh\n' "$BACKUP_DIR" >&2
  fi
  exit "$ec"
}
trap on_err ERR

# SYNC:BEGIN native-runtime (standalone verified components; checked by scripts/check-sync.sh)
CC_NATIVE_ARCHIVE_SHA256=c6625f86631ffe523bec4c339ca18f92a888922edc24000f969f70199bf79cb1
CC_NATIVE_LAUNCHER_SHA256=f0e956f178df08f2288c1b73b4ee7f9b46659884a1e516f6a8d74631d1b25076
CC_NATIVE_SHIM_SHA256=c8c9c234f681593373bbabf0b449db45036f34aa232bb943bdaf8ac40ede37a1
CC_NATIVE_SOURCE_SHA256=25d5ce0bc1d895806d832e00c12df09641aae00277101078f570b44b8db74c7c
cc_native_payload() {
  # NATIVE_PAYLOAD_BEGIN
  cat <<'CC_NATIVE_BASE64'
H4sIAAAAAAAAA+xbC3BUVZo+t28eTQghQIAIg93hsUsy5p1AA27RDYmCBomxHfEx1el036R76HQ3
3R3ktWsUt5YZt2q4A+u4Lo/4mFmSqpmlNCjoKC+ddR13Rl1Fx3U0QdYCnbJg5ZEgsff77z03fbrJ
dcZaZ2urdi/pe+7/nf+c/z//+c9/zrn3EPJ2hX0BJcb+hFcVroX19VqKKyOtra1LYRxfWFdbx+xV
f0qljKsrnvDG7Pb/CVH/G6/7GptusEjSKC2zZxlRgUk67eR4t9AZTuZgebjPYMUsB3SWwJeZVlnS
U+uoHL1clOOZ6VSWnkpCmv0V7ekuSU8NRahcjpjvTU9f4XK7C8Yut2KuTq94Mj0t5ux2ll7O8gfk
RaX01LBLy38k/FlfQ0/DLs28XMNEnc5M72HpaRZPb0W5HPb1ryz+28b1yUwfYempIa8yvjGeUDor
24LhylAwvFaJLagjnNr/IG+PK+yPRYJ+zbax2v9eFKheUFPnqF34jYcS0nPyGPgEE3yGCX6dCV5r
gi82wZeZ4DeZ4Lea4HeZ4K0meMAED5vgCRN8kwl+vwm+zQT/oQn+YxO8xwT/KX6TxsB/ZsJ/wAT/
hQl+zAT/ZxP8dRP8HRP8QxP8YxP8UxP8nAl+yQQfMcEt0th4ngk+xQSnyPpN/ZPwbwbkFPKafROy
tfpnp6ZDbZz/GU9nZKri8YSCbT5PMBxM4Nm3wevxJpQNGhFTOoIIdDEg7ZHYWtahJJTwehZPxHyd
URaJKmF/MMZiitdPKeBEJMTi4WgsGE60sxAWJQmtTBfiYDuxs3aQce3uY+2+UCSuaLUFYqwrTJEU
QpVYLBxhWh7VajD5gbN2XnVcV0TZoPjWs2gXqoQSoag3EaDqQhCEJExKQlIU0jXh98aCCYV1rqVq
20MR31pNdWLVNND0X+vRHnzRjYzMUhGPsKaVy5azSr834dVvvkhnBYzS2bWhsj0YUuKVXfGYNhVU
VNAfUShKxf0hKs/Y2Tbd1HJWuumHTHDmS8cD3Iman0zHizhu5fxSVmqtQdd8jluyUnMsXVUCbhFw
h4DLAu4UcFHVFQIurmeaBVycl9cIeK6Atwq4VcADAj5OwKMCnifgGwR8vIB3C3i+gG8T8AkCvl3A
CwT8EQGfKOA9Al4o4PsEXIzD+wVcjA8HBXyKgB8R8CIBf0XApwn46wI+XcDfFfBiAR8Q8GsE/LSA
i3HjrIDPFPAhAf+WgDN/Cp8lwFYBv1bACwXcJuDFAm4XcLuAlwj4fAGfLeBVAj5HwB0CPlfAnQI+
T8CXL/fc4nKv/E6jZ5XrFteNjYhLIcWXUPz2qHdjKOL1V1IIVOzBuL0rjJjFKkKKN65UaLHHzubF
K+fFcbfPi+ex8nKfrzwa6wor5VohLbh1JYKRsB0BJxoJK+GEvTMYjwfDHUvsMQWc9mAYrKEQNr5N
DZ7mlsam1a6GPxipEoiKPm84HElQ+Sj0RW0JbzAMtdcrsTgkxlk80qnYI6HRhsShRBdIKtWmoEBn
ZL3iv6q9aKZ3vTcY8raFFENJX8jb5VfY8ibX7Q2NnuWrcXOvam5Y2WJo4YtEYv5gmAwVo7hObWZ3
68W+awceXK/YQ3yLv1gzFq+gYeVtrmVNjR7X7e7Vtzc3uNyNLayaBcPrvaGgP1UZntZ1KfFEZrMN
pbVOiQu92ey6848yJUI89VKlrmu5L4KbV1/3V1IGTUg0AxgadXrD3g6lk3rSUCnGKoLh8i6a4jJt
mbK47gqKoOFtbjSWzQv5jTZFY0rUG1MMc2F2DMYiYRLF/Eo75k7FXx5CDtNczM8qo7GIrxIVaC4K
X5ZmykvWMD2eOjApRJFuR7od6ZNIaeo5gvQg0teRvoZ0LiaJK0j7UagBE4x1vL4XLEQw3Yc0iuA5
IKxNpE0tTNpyrTQz36bFB4pBR5BPcllDeUOBc0X+rMI9lt08jjrwG5JSMY+wJo59S8BatcGZkkP7
EWrTFfC5jbrtqNu+w7Iza0/Obmsi32ZfUcD+7a0PftdQzhqY3j47tZcmpoaC1jX5s1qJ++9yHrb+
OO+R/L8veLTwHybvKtozbXdxnlyVm29rXUMVvH3inXd/+96/v4+Kxs9H0d/jFxhnyC3okZpIrCEU
JAp98DvGaMNYDP22g9dq0XidzfmznIbMXfl7CnYXygNSvs3ZrAt63yjXjHKtsHUrTerugiqIqNLL
7bLuydudnyfbUayqSSuGUk3gvR6s28C/DRNgQNLkNbvzZzWLbdxVuGfy7qI8eS5KN7uN1mlN0+y6
d6789izW/ea1+A3ITKWuWTpHfjspS2+MbJZ7R44zFTbYX4ofO8Ui1o2u4dK/dA3Pl6y/smWzcwNb
2c8G5O6/eAha2+zy29t2ZhWeHs+GEZv3f4T6BmVb37Ju1/A9MtvpgSz0a/9ZmfUxi+3EEdlzgrBB
0FSWJZOFlM7ekVXollkR5RH9xI90mvQa2fxi7/nVUu8I6sZedD/pFt/kGrZCJ6s05VMsitzWkeU7
ggXWh4qy2Rul93uG7NLSE6flor5EMnng/GpX78jmY/sOoy6SP7L5ud4rEan3coeld8gj9168Iwv1
Z2v1Jyc630gel974XGZlpIf9N8nCC7LUV4+2wFn7rcy5yPYyW/fYTMjMci4KzGT1901j61zXMndP
jnN4MJk8W1JYq5aDv2cWq3+6wDkcv4b1ByzORdYz7FZbKav+qJi5+/OcwwcmO4cDBUwdN+hxWLOZ
WnaU3eopZeu2JpPupYcgYzpzU14pyi1FuTlEnxub1zVNzzN4j08FPdXpMPieAF/pVFa/D3qM4zzH
qP8OsHXeIubel+Nc9IrM6nrgC/u+QidpSrpOWyeb6/TYpHSd5ky6WqfvF7L6wfFOdQB9VdIjqUUW
ttM5fWjhRdh/ADgD9gGw7ums/xJ85out3qeu/I33qSHYufjDGvWybCsbkKf3/RY89gnonyb0D2S3
om7sy+vns+6Wy7K17FIyOX1cM1ONPliO/PnQZVsyWT9MvtnE/VbqbnkVdVnZzIds0rc+pfLyl0n3
wEQ2PJDrVD/iOvnwm7uaxs4DLSfl4r6jVCbLeattZGm17wr4wTsoSxrvi8g78kWy/vRtzkPWCUWT
bSXOda4vku7hu52HnkfeUpmtPXqZlyH/+f1irdxB5LHLyX7SbwB1Sdkk65q+Z4APYLwN4PlZep7I
DtEz8Z8Z7xwmnYNDyf4zE52HlmazamkIdVP5rO6Wp8HTeinZj/XYok+AnZZdi05fTNYNTHQOl6Lc
qH0uJt0rgkFHKfo1ABsNbmVqNvXDheRCWxb6Fr6DOKC1MUbtO486cnXb7CEZnyfrejQ7Og/ZxrF1
d+XunfEw+oD6ivIfha8NyNPK9pL+aDPbcL16Br5HY1uzQdNC1frXruGTeF7mcKh25Gl8xYvUFpT5
nGxCdM8S9RbQO2R2YMyyc2vUSVQW/tVE9szX/WgVnsl3eopZv+FLCTP53egPyTm8gcpbu1uOgq/n
SlIb04EryTqKCfORnjd0al2k/oqBVyb/G6M+d6162EzW+wvUg5q+08rWQN6YPD0O9Z94mwblKX0v
Q1ZrDqvXZL+0UPehujr1JNq32iLkbV+QlreC+jOb5w3wclUOdTb8wIW8niyeZ63T89AuyltM/Y22
DUD2oDy1b7GZnkVLNLuVaT7a3RLn7Zptxv9SnbrRzC6n6tWYWd7ZJepa5C2GbuRfJyTIG8e0cTN/
qcth+PQcjPk8xIDxa5iafw9TV2H8n5HH952W8/vWws//Fr+fIzZ9iNhEvIcRR+4fSbpvkpyLbjqj
xaxqGXQZylG8uxm89/F45wFvCcZ9KXiNePcExvgZxJQ8Po5E/lcvJ+tpzFL/PQ59nZcxfjR6at8e
0EeGiZZG48tH6OtTyP9HKRVntmJcD+ZS7JRUip1PIo8NIc5sbh6NM/dfQpzZ2nzoMUmPM9IlPRYc
AN2Dcf+slD5G9/MxSvnUV5T/nsT9YP/16nENt5VhnlQxT6rnVzdi/mzAPLoc8+kyzKs01/5yH82z
Y/bVinrNJ35CbcRY+gzyklstWHdYez+/mQ2PyBbEFKauI5tA7ukpqZiJcef+fKbzUBh591nY2oHp
e2dYNJ+ylY1sXoHyzmHUpepz/C96ryBGXrzDgrld1uf26frcfh7z+eAUp3oB/lFyRFLvxfjpmTC0
cBBtonlfm4uAY322szUfOmyNjuowOJ65Lz4UPbQKeR9CBy9oKjeAfqMy91G78lj/6JwGbBMwOzDE
WJVxWosV4BnkGPGdBP8FYAeOSWoXeLqtrL7fUvTQNsQZ2wuYe63M3Z2DmJuN8Un5uexABCnJKnFK
6m60g2Lz0RzmDgKXtzh3aDYfWKKSLIr/7AhTp1Ef0lwGG5wCrsedGpXyfNDjwSP6vJYv+NqcLOb+
yOA9X6MOzAEvZD4IfWhekoh3i3ybbZJ13SsW5j5PdoSMkhXbNZmS1BOzVHW33Ej2kYYW7vwr545B
1IE+KKN2NwK/qM1zU8tmaLYt+pRZnZtOwyeLJDaF+rmIdU9GzCmbjPwUXVSGfuW+uBx97kSfL4MP
vqT5YHceX7PBfiXYcY5sfqH3yh0SfMKi+0QufEK2YL0HnwBN/fImI/sIvjfJuc6by9wX4Hu/Qd5h
9PsgbGzY7RTSB5+ETWTdbjRWX2DCOM3O4D2/WKXYafA+xdLtrOU5uluyaIxiq/BrxsdoI9ogM/dj
0Jd49pHfWrCmk+88aOhZAts/vfXOgz9h+hjBuHe7rNtbSDeyP/XDx9Q+NrTQhXhJ/v4Z6G6J5uMp
Zc/TvAW7wi4q7AKbYkzfQWP6uGZPyqOUeGlNNbL5eW2cDXksiAMy7Jql21UueYP8j+yqtf2169Ue
7C8kjPn1pDc9Sz0tx/Fsz8XYQ5mTye4W8gfMz+q/Mn2M/JDpflGM9pNv7AC9N4ede9fCDn07m2zF
1BKMh+T36hwvUTuy0N9Yl9vuh61gSy3+vAXftjL1cR9TD2Md9yL4nDLr70L7zyN/54kaLQ9xBD5Q
1PcM9XELWxdAvDmQwybZsYfA/rZ/HPzo+7ATra+MGC/DvuMCAW0+CGKdRDo/QONwCzv3LxJtH7sn
Z8NXv8tScXZA3nsX7APbNnB/XY74ST778j5uW02PR8g2kHUBdqZ929nNh3urEFMn/cg1XPhAvmrH
for2KMZPy3sYeY/reRr9KOhjAr0H9EmBfhy0ZUKK/ino2QLdB3qZQP8cdJtAP0W6CPQzJF+gnyP5
Av0iyRfoYyS/wKC3T/olyRfoV0m+QP+a5Av0myRfoE+QfIF+j+QL9AckX6BPkvyJKfpjki/Qn5B8
gf6M5Av0f5J8gb5I8gX6MskX6C9JvkBblkF+YYrOAT1boPNALxPoAtBtAj0Z9AMCPQ304wI9A/Qx
gb4W9EmBnk3yJ2m08U73z/lHBuNbw50Z9Az+YLzrNd71f5FMRjifBonfMOgyvhX0WNPLbeCp8W3A
eKc9zOszvlUY78CLOaPxzaOVf+QwvnUU8vfXxvsmQ67xDcPOGY1vC4Y849vH9byA8U2ijbf3wpe6
Pnaef5brt59X/CWnr3A6mbLHN3rZbf+fflWa5BfLuPhZDvv86jrHgtqamtrr7N+OdkRwb4uEEkhC
CSI6Q4S1eeOK305vnesddYvqHG2l9Ao83GG8XLfX1FRUVVTb5wcSiWh8cWUlf2Nc0RGJdISUeKQr
5lMqfJHOykQkEvIFvHTIJLS+szwai3yPXlvX+BfUK3XVVY6q2tpaR5WyoF1xKFWOtur2akfNAp+/
pq29rcq3aFEpY03a4ZTF9qamBntNdUV1hYNl6KKDjYwGy1LcJUn6omACJeR8+Elt4Av66F23r9Ib
8wXKoVpnJFyp44z5Ygkl7K+47Y/wVp1jwui5LOOicWoBvoXjazheyPm3ZPBP0eqactX5pXLO/1YG
fxXHT2fgtRzPyvhIv4DrY3xfdXP8Bs5flMG/kmtl6GNcTdq9iLVm4Ku1+1TtXbp4tWj3fNYzMR2/
nVF7LVedSwpo9xRuXGs5visD7+L4zgz8Po4b8c24tnG8J4N/J8cHMnDsLZjFkrK/EUfv4rhhf+Pd
vZf8y5KyjxHXN3N+o1+M9/pYm8JXzl01Pvdr9wmj38mN62mm96ObC2zlLvoix/v5xBXg+GscH+If
QY1+f4fjTfwjqJW3+7R2z2MbxI/KTD+HMlb/fqbdr+5fOp8iCbgxbyVN+C2avtNY5pUvjWamXTYT
/AfUDsvE0XN5xpWtnVtJjVOjH6sMnNt5O5/P6k3OuYRN8B+Y4LtM8CdM8D4T/CkT/DkT/KgJ/qoJ
/roJ/q4J/oEJfsoE/8QEP2eCD5ngSRM81zI2XmiCT7OMfY5slgn/PBP8OhO8xgRfaII7TfAbTfDV
Jvh3TPC7TXCvCd5hgnea4DETfJMJvtUEp2/HCSUWZRXhSEKpMBYSQT999q3wbwzHN3ayio5wVwWf
79MIT0wnA954QOdOAIkpIS8R/CkaQk2xCH0DZxVKwNMe83YqnoA/lqJYRULZAC6NFSW9nVgWYDWT
0G68BiUUi3iidFAs3AEurbq2eJzRQqdTV1dp6+rwhIJhVAi9E942pAE6lKU96Smbu4F56LB7wtOJ
hRGR7cFw0OONxbwbPfcGEwFPnD76h5VQnDL1P583FPKk+DTUn/oj43m48Ty68QxUU1R7ClNLtSes
dljYv9Zj2JSe27qCIb8n3NXZpsSYcVahwkeS6LCHRz/SQd/clXhcbwCLhtACD50mYKMH7fi3/5Ru
Hs8NLa5VjZ7GWxo8HgPTy3uEJo0FkZ6akdJP+Omn+zwBNDgEiffGvNEolB499OePR3hm+nHAaCJA
x+WMs4D/108HehruvMW1auXysYbl1734Unt0X2r2/whEfvGibW2uUN7sHLtxZR43pGXQeKG8sQ40
0u08zeWyjXWase6mM1G0ZzXKG/taI23iuLG8tGSkNUzfAxu0sQ82UjtLl5+pvwu/i0J5Y59tpMZ6
05AvnjGk62aeZ5Q39vFG2pZh8Ez7/1c7VxfbRHaFx4QUmAAlpfzsQ5ULolWIDPj/Z6WITOwJnq1j
B9vZkFVbGNtjPK3jcWxnCVJXgoqq7UpZAZW2alFFeam6ec5KW7Vqd9U+VKs+LC/VPkKllbq0D9tq
l4aWrXvOzL2O58ZOKF2QkOYD5Z45vueec+/8nXvuuZMV2BzGAotTsJLFKXj9bPy+TuXHGX+HveyM
Uwx2kT9PbfLRY+aPsvJdzk93caUh2K+/XvsuGPjxf4WTZ/4qK//ADRg//t8T1vaoIJjfycqVXfb6
vP6lNXmCx/y8/hzX/z32Q+E61c3OT3u/Ck0mZPtbWDyI2c/auUH1M3mW7/sRTToknD6+/z/j5Fkc
ag9NToxsMn5vUB6TT9B8Rbbf560Be33++n2L09/eH0TlD3L1ef2/4fSz+dy5I93r88e/o/r5DS5M
/i7H56/fPwrdY2USTdZUesgzvC/Y86AZrlL5Mj3xOC3EHC/+/rsj2POlGVbdVvmPTfTf6yF/zwpo
CD/scf86sNCZa/mksPH+Ty/84/Z/AiPg7P98Kui1/5NhjJU7O3kReJ6PwTN896b7P7/vspfs/sfD
jfZxerbbS34/Zvv3hL38iFZ/b1t3OUL9AvIDe8lAGEHl2D7OXvreE+wlv4/zUe1kY/64+zF7AdXz
72ym7wvQsyv04cnCrLsp/xf9dv5+yk9S496n/MOUf2Sbnc98GrZvioy5wP8il5D3+5vuh4GfvH35
3K9/9fzthP+6Nd3QhGIFJ93mQQ1mfEZDXzzbqKkXqp107TH2EwEO0hcZv5+npxZqE7OmMwdfPiPH
pqRcYvT/SXKvrG28N/Nmzlq5tix3pjUwdrsVE27PwKv0474ty7imf/96/AHmz+x3CW/i2vPdf7Xg
EXnp+gGWx3F96wMY4BXM8cA8mL2ClcvwZ/N4n5n3tNXM3bFozAF5e8vJP4Gua6DLzOXAPI6HZ6V2
Lgeupa+2Wgfg9K1sB10fgp6R746t4tr7u63Wm0Offv7vb2BeYt/QCNY/uXhy1cxDEoWVe31Dyx8C
H20duN/ag2vy7sWR1RdAdsgl/hV8/NzOxW+uVlqtlSXXWPS3u1zzrlYrt9QPtNc1f+s/QO8Aut81
LyG9C+hp1/zdT4EeBHrQZeaKLe0Dep9r/hDSzwH9imv+nYdAf8lqU0X6ENCj0D7SX7Zkb/0b6KOW
LOaGLh2zZGFcc0tei38Z6SDQKrSPdNTiv/MA6FHaPtIS0BK0j7Rs2XxrFWgF6NPQPtKTQB+C9v8J
9GmgPxHMXDHMAf1b38DyL808sB0jJxeHV62chKE2/cjXyOtr1wimyB+6tPMaXiOv0ZyOO6/br5FX
W60ffVbXiJnjPYD5ZMI1Ps+b2foS2LTa1w+2bl2euRF/8HFf3/InYPt9sB1zBw8wuwXL7nNgN+aO
jt0Au/uY3QeXvwZ2w40c+MA8xhy+/WDrPpqzt3d5m9mH9fwPQPaOrT8yzQdZy6djuXTYr/uP06+b
G/TLY/VrhPXrpr1fX3mK/cLnH81vuTr4avzBnvEj3fJbrg6+Br/lj9jyFU7QcoN8BBMsf+Av1A9n
7jjz/9u+O30+98ofYPPgXvkDV2jDLH+ALcuw/IEz3SYpG4F16FHXgTeBFXtZv/5mTdPX3sMMXzRl
Btr+CTOHCDiGnxOG6UT+Eh0Xt1m/Xxim7bxE6/tpO8NcO2OU7+H4pyk/wvGtafXAOn+pZP7tF57j
7Ncpf5jjV8y/3KIf4Kf4Z8v2tn/EgCevm5/ystDdr/m20N1/uSJ091+uCt39F/saQJc4vy263yOK
3zWAbw/d9w7Xs5nZsUZZn7Pi4ZZPchxDskJdM6OuZzFc+y252qxfZL6K9XuHM7OOUbM4nYH8/80F
++wiuHj5dsZP2X3OyquU3yd0j5+iO98Zv2T3OSvdHXoEYX38ZK9gj1+y5wgrueXddfED3MPbGX9k
zzlWMjtd1NZu8d/O+GP7gUjL72yi/5hgj/+x+4SVi1zAj4//+dfkiclgBrJ5C1efv+cigj3+157n
UHk2L+Ljt6wdSbDHz9oBJzZP4/Tx5+8FwR4/I1SezfPucJMpfvxmeXk2L3xE/d8QusffmPxRjs/H
3zD+3O3VNEXl2X2A4eDdwvrrxxC6x78O0hfl5R76GS72kP8xlf/5JvIOnm0klZicyspPVMfG8T+P
zxMKc99/C4V9Pif+9zQwqeRIUi9o1YYmijGjdrGuny83yXDhKPF5fCFySjPq5zWSw8X1OhlfKJTV
qloVxSmtbn5RARxgvUHKWl3LXyTn62q1qRXdpFTXNGKUCNQGaTdpGkStXiQ1cJlBwMjjNxPAGSIq
KYBKEWo2y9BMwyg1L+BWfLVaJGqjYRR0Fbf1F43CArpLqvlJAjO+QoabZY0czlKJw0dNJUVwa0S9
SvA39hPB1AZjAb8bAK6VXsA23ESvFioL6JC1f67oczrVgOLmODREaHShAT1AO91kzijqJSw1s1u1
hXxFb5TdpKhj0/mFJjAbyDQH1I39OAHD1tAqFRFa0MFus69r1pl10PQaDmiTDlEDORfKxpy9J3pD
LC3Uq6BSM2WKBgyZqdHMbgUOVi8ZlYpxAbtWMKpFHXvUeF4Uc/CTmjde1sy+WKe5ajTBVMsEPAG1
tbNKf2qU1UoFv1thDRjoheFVO7pTR/VwD1WbulohNaNu6uO7eRz0J2SSTU/kZqSMTJQsmcqkX1Ti
cpwclrJwfNhNZpRcIj2dI1AjI6VysyQ9QaTULPmqkoq7iXxmKiNnsySdEZXJqaQiA09JxZLTcSV1
ioyDXCoN17ICVzQ0mksTVEibUuQsNjYpZ2IJOJTGlaSSm3WLE0ouhW1OpDNEIlNSJqfEppNShkxN
Z6bSWRnUx6HZlJKayIAWeVJO5Y6DVuAR+UU4INmElEyiKlGaBuszaB+JpadmM8qpRI4k0sm4DMxx
GSzDD25YqqBTsaSkTLpJXJqUTsmmVBpayYhYzbKOzCRkZKE+Cf7Hcko6hd2IpVO5DBy6oZeZXFt0
RsnKbiJllCwOyEQmPekWcThBIm02AnIp2WoFh5rYzghUwePprNxukMRlKQltZVEYu8gqHxc3f7A4
eCYwp1b1En5N5QkCX+qhQKDX+98T8IfWff814HXe/08DjUJZm1NH6QoFXZw4Zn0K54RXrNW1kr64
2UKHyBYzRkseLRoMlbzhSLHkiZR8vkik4M2H/fmApoVL0XwgFApGI5GA6tWC3lAppEaK4UDI7y16
876gJxwSMdgxWogUogWfP1AKRbzBqN8P8nk1X/LkA4FoMR8Ievyhkj+gqj6/L5+PBvz5olqKqIWA
Rytq/rDqFa2dIKO+YDFY0Dz5grcYiQYjnlAx4vdpHk/B6wPzoqGAV1Xh0BcO4yJ0OFIKhlFHPlLM
hwOFcMF5zDlw4MCBAwcOHDhw4MCBAwcOHDhw4MCBAwcOHDhw4MCBg2cE/wW2WPXCAHgAAA==
CC_NATIVE_BASE64
  # NATIVE_PAYLOAD_END
}
# Shared installer and generated-wrapper functions. Embedded in both standalone
# installers, so installing needs no extra download.
cc_native_paths() {
  NATIVE_LAUNCHER="$PREFIX/libexec/claude-code-android/launcher"
  NATIVE_SHIM="$PREFIX/libexec/claude-code-android/execpath.so"
  LIBC_PATH="$PREFIX/glibc/lib/libc.so.6"
  TERMUX_EXEC="$PREFIX/lib/libtermux-exec-ld-preload.so"
  [ -f "$TERMUX_EXEC" ] || TERMUX_EXEC="$PREFIX/lib/libtermux-exec.so"
  RUNTIME_ID="$CC_NATIVE_ARCHIVE_SHA256"
  NATIVE_LAUNCHER_SHA256="$CC_NATIVE_LAUNCHER_SHA256"
  NATIVE_SHIM_SHA256="$CC_NATIVE_SHIM_SHA256"
}

cc_native_ready() {
  [ -x "$NATIVE_LAUNCHER" ] && [ -f "$NATIVE_LAUNCHER" ] && [ ! -L "$NATIVE_LAUNCHER" ] &&
    [ -f "$NATIVE_SHIM" ] && [ ! -L "$NATIVE_SHIM" ] && [ -f "$TERMUX_EXEC" ] || return 1
  local launcher_hash shim_hash
  launcher_hash="$(sha256sum "$NATIVE_LAUNCHER" 2>/dev/null | cut -d' ' -f1)"
  shim_hash="$(sha256sum "$NATIVE_SHIM" 2>/dev/null | cut -d' ' -f1)"
  [ "$launcher_hash" = "$NATIVE_LAUNCHER_SHA256" ] && [ "$shim_hash" = "$NATIVE_SHIM_SHA256" ]
}

cc_require_installed_prerequisites() {
  # Maintainer option: use a Termux that already has every prerequisite,
  # without upgrading or reinstalling packages. The prerequisites are checked.
  local command package
  for command in bash curl jq base64 sha256sum tar gzip timeout stat realpath dpkg-query mktemp cmp grep cut sort ls readlink dirname basename uname env date touch mv rm mkdir rmdir chmod; do
    command -v "$command" >/dev/null 2>&1 || { printf '[claude] missing prerequisite: %s\n' "$command" >&2; return 1; }
  done
  for package in bash curl jq coreutils tar gzip glibc glibc-runner patchelf-glibc termux-exec; do
    [ "$(dpkg-query -W -f='${Status}' "$package" 2>/dev/null)" = 'install ok installed' ] || {
      printf '[claude] required package is not installed: %s\n' "$package" >&2; return 1;
    }
  done
  [ -x "$PREFIX/glibc/bin/patchelf" ] && [ -f "$PREFIX/glibc/lib/ld-linux-aarch64.so.1" ] &&
    [ -f "$PREFIX/glibc/lib/libc.so.6" ] && [ -f "$TERMUX_EXEC" ]
}

cc_install_native_runtime() {
  # Switch to the new helper files in one step. Keep the previous files so a
  # failed setup can restore the old link.
  local base="$PREFIX/libexec" stable="$PREFIX/libexec/claude-code-android"
  local generation="$PREFIX/libexec/claude-code-android.$CC_NATIVE_ARCHIVE_SHA256"
  local stage archive actual entries target linktmp intact damaged
  printf '%s' "$CC_NATIVE_ARCHIVE_SHA256" | grep -qE '^[0-9a-f]{64}$' || return 1
  mkdir -p "$base" || return 1
  if [ -e "$stable" ] && [ ! -L "$stable" ]; then
    printf '[claude] native runtime destination is not a managed symlink\n' >&2; return 1
  fi
  stage="$(mktemp -d "$base/.cc-native.XXXXXX")" || return 1
  archive="$stage/runtime.tar.gz"
  if ! cc_native_payload | base64 -d > "$archive"; then rm -rf "$stage"; return 1; fi
  actual="$(sha256sum "$archive" | cut -d' ' -f1)"
  if [ "$actual" != "$CC_NATIVE_ARCHIVE_SHA256" ]; then
    printf '[claude] embedded native runtime checksum mismatch\n' >&2; rm -rf "$stage"; return 1
  fi
  entries="$(tar tzf "$archive" 2>/dev/null)" || { rm -rf "$stage"; return 1; }
  if [ "$entries" != "$(printf 'launcher\nexecpath.so\nLICENSE\nmanifest')" ]; then rm -rf "$stage"; return 1; fi
  mkdir "$stage/files" || { rm -rf "$stage"; return 1; }
  if ! tar xzf "$archive" -C "$stage/files" --no-same-owner; then rm -rf "$stage"; return 1; fi
  for target in launcher execpath.so LICENSE manifest; do
    [ -f "$stage/files/$target" ] && [ ! -L "$stage/files/$target" ] || { rm -rf "$stage"; return 1; }
  done
  actual="$(sha256sum "$stage/files/launcher" | cut -d' ' -f1)"
  [ "$actual" = "$CC_NATIVE_LAUNCHER_SHA256" ] || { rm -rf "$stage"; return 1; }
  actual="$(sha256sum "$stage/files/execpath.so" | cut -d' ' -f1)"
  [ "$actual" = "$CC_NATIVE_SHIM_SHA256" ] || { rm -rf "$stage"; return 1; }
  [ "$(cat "$stage/files/manifest")" = "$(printf 'schema=claude-android-native/1\nprefix=%s\nlauncher=%s\nshim=%s\nsource=%s' "$PREFIX" "$CC_NATIVE_LAUNCHER_SHA256" "$CC_NATIVE_SHIM_SHA256" "$CC_NATIVE_SOURCE_SHA256")" ] || { rm -rf "$stage"; return 1; }
  chmod 755 "$stage/files/launcher" || { rm -rf "$stage"; return 1; }
  chmod 644 "$stage/files/execpath.so" "$stage/files/LICENSE" "$stage/files/manifest" || { rm -rf "$stage"; return 1; }
  if [ -e "$generation" ] || [ -L "$generation" ]; then
    intact=1
    if [ -L "$generation" ] || [ ! -d "$generation" ]; then
      intact=0
    else
      for target in launcher execpath.so LICENSE manifest; do
        [ -f "$generation/$target" ] && [ ! -L "$generation/$target" ] || intact=0
      done
      [ -x "$generation/launcher" ] || intact=0
      [ "$intact" = 0 ] ||
        { cmp -s "$stage/files/launcher" "$generation/launcher" &&
          cmp -s "$stage/files/execpath.so" "$generation/execpath.so" &&
          cmp -s "$stage/files/manifest" "$generation/manifest"; } || intact=0
    fi
    if [ "$intact" = 0 ]; then
      # Missing or changed files: keep the damaged copy aside and put in a
      # verified one, so rerunning the installer repairs it.
      damaged="$generation.damaged.$(date +%s).$$"
      mv -T "$generation" "$damaged" || { rm -rf "$stage"; return 1; }
      if ! mv -T "$stage/files" "$generation"; then
        # Put the old folder back under the name the active link uses.
        if ! mv -T "$damaged" "$generation" 2>/dev/null; then
          printf '[claude] could not replace the damaged native components; the old copy is at %s. Re-run the installer.\n' "$damaged" >&2
        fi
        rm -rf "$stage"; return 1
      fi
      printf '[claude] damaged native components replaced; the old copy is at %s\n' "$damaged" >&2
    fi
  else
    mv -T "$stage/files" "$generation" || { rm -rf "$stage"; return 1; }
  fi
  linktmp="$stage/current"
  CC_NATIVE_PREVIOUS_LINK="$(readlink "$stable" 2>/dev/null || true)"
  CC_NATIVE_PENDING_LINK="$(basename "$generation")"
  ln -s "$(basename "$generation")" "$linktmp" && mv -Tf "$linktmp" "$stable" || { rm -rf "$stage"; return 1; }
  rm -rf "$stage"
  if ! cc_native_ready; then cc_rollback_native_runtime; return 1; fi
}

cc_rollback_native_runtime() {
  # An unsuccessful installer must not strand an older wrapper on new helper
  # bytes. Restore only the symlink this run published, and delete no
  # generation.
  [ "${CC_NATIVE_COMMITTED:-0}" != 1 ] && [ -n "${CC_NATIVE_PENDING_LINK:-}" ] || return 0
  local stable="$PREFIX/libexec/claude-code-android" restore
  [ "$(readlink "$stable" 2>/dev/null || true)" = "$CC_NATIVE_PENDING_LINK" ] || return 0
  if [ -n "${CC_NATIVE_PREVIOUS_LINK:-}" ]; then
    restore="$(mktemp -d "$PREFIX/libexec/.cc-native-restore.XXXXXX")" || return 1
    ln -s "$CC_NATIVE_PREVIOUS_LINK" "$restore/current" && mv -Tf "$restore/current" "$stable"
    rmdir "$restore" 2>/dev/null || true
  else
    rm -f "$stable"
  fi
}

cc_merge_settings() {
  # Preserve a settings symlink and atomically replace its resolved regular
  # target. Anything but one JSON object, or a non-object env, is reported
  # without changing it.
  local requested="$1" target="$1" temp parent
  if [ -L "$requested" ]; then
    target="$(realpath -e "$requested" 2>/dev/null)" || return 1
  fi
  if [ -e "$target" ] && { [ ! -f "$target" ] || [ -L "$target" ]; }; then return 1; fi
  parent="$(dirname "$target")"
  mkdir -p "$parent" || return 1
  temp="$(mktemp "$parent/.cc-settings.XXXXXX")" || return 1
  if [ -e "$target" ]; then
    if ! jq --arg preload "$TERMUX_EXEC" '
      if type != "object" then error("settings must be an object") else . end |
      if has("env") and (.env | type) != "object" then error("env must be an object") else . end |
      .autoUpdates=false | .env = ((.env // {}) + {LD_PRELOAD:$preload})' "$target" > "$temp"; then
      rm -f "$temp"; return 1
    fi
    chmod --reference="$target" "$temp" || { rm -f "$temp"; return 1; }
  else
    jq -n --arg preload "$TERMUX_EXEC" '{autoUpdates:false,env:{LD_PRELOAD:$preload}}' > "$temp" || { rm -f "$temp"; return 1; }
    chmod 600 "$temp" || { rm -f "$temp"; return 1; }
  fi
  jq -se 'length == 1 and (.[0] | type == "object")' "$temp" >/dev/null 2>&1 || { rm -f "$temp"; return 1; }
  mv -f "$temp" "$target"
}

cc_context() {
  # Hash small components; avoid hashing the large Claude binary on every launch.
  # Nanosecond ctime/mtime, inode, device and size invalidate local replacements.
  local metadata hashes
  hashes="$(sha256sum "$NATIVE_LAUNCHER" "$NATIVE_SHIM" "$TERMUX_EXEC" 2>/dev/null)" || return 2
  metadata="$(stat -Lc '%d:%i:%s:%y:%z' "$1" "$GLIBC_LD" "$LIBC_PATH" "$TERMUX_EXEC" 2>/dev/null)" || return 2
  {
    printf 'native-health-v2\n%s\n%s\n%s\n' "$RUNTIME_ID" "$hashes" "$metadata"
    # These inherited controls can alter loading/runtime behavior. Include their
    # values only as hash input; never store or print their contents.
    printf '%s\n' "LD_LIBRARY_PATH=${LD_LIBRARY_PATH-}" "LD_AUDIT=${LD_AUDIT-}" \
      "LD_BIND_NOW=${LD_BIND_NOW-}" "GLIBC_TUNABLES=${GLIBC_TUNABLES-}" \
      "BUN_OPTIONS=${BUN_OPTIONS-}" "NODE_OPTIONS=${NODE_OPTIONS-}"
    uname -srvm
  } | sha256sum | cut -d' ' -f1
}

smoke_test() {
  # 0 is --init-only success, 1 a crash, 2 inconclusive. The probe uses
  # isolated user settings, HOME and working directory.
  local payload="$1" temp started elapsed rc limit
  [ -s "$payload" ] && cc_native_ready || return 2
  limit="${CC_SMOKE_TIMEOUT:-45}"
  case "$limit" in ''|*[!0-9]*|0) return 2 ;; esac
  temp="$(mktemp -d "$PREFIX/tmp/cc-smoke.XXXXXX")" || return 2
  mkdir -p "$temp/home/.claude" "$temp/work" || { rm -rf "$temp"; return 2; }
  if ! TERMUX_EXEC="$TERMUX_EXEC" cc_merge_settings "$temp/home/.claude/settings.json"; then rm -rf "$temp"; return 2; fi
  started="$(date +%s)"
  if (cd "$temp/work" && env -u BUN_OPTIONS -u CC_NATIVE_MANAGE HOME="$temp/home" CLAUDE_CONFIG_DIR="$temp/home/.claude" \
    CC_NATIVE_PAYLOAD="$payload" CC_NATIVE_STATE="$VERSIONS_DIR" LD_PRELOAD="$TERMUX_EXEC" \
    timeout -s KILL "$limit" "$NATIVE_LAUNCHER" --setting-sources user --init-only </dev/null > /dev/null 2> "$temp/stderr"); then rc=0; else rc=$?; fi
  elapsed=$(( $(date +%s) - started ))
  if grep -qE 'Bad system call|oh no: Bun has crashed|panic\(|bun\.report' "$temp/stderr" 2>/dev/null; then rm -rf "$temp"; return 1; fi
  rm -rf "$temp"
  [ "$elapsed" -lt "$limit" ] || return 2
  if [ "$rc" -gt 128 ] && [ "$rc" -le 159 ]; then return 1; fi
  [ "$rc" -eq 0 ] && return 0
  return 2
}
# SYNC:END native-runtime

# SYNC:BEGIN prompts (questions, optional packages and endings; checked by scripts/check-sync.sh)
# Optional package sets. Required packages are installed separately, always.
CC_DEV_PKGS="git gh wget python openssh tree make clang file xxd htop bat fzf poppler tmux"
CC_API_PKGS="termux-api"
CC_REPO_URL="https://github.com/ferrumclaudepilgrim/claude-code-android"

# Google Play Termux can't run the glibc programs Path A needs; Android blocks
# them. Stop before anything changes.
cc_refuse_google_play(){
  case "${TERMUX_VERSION:-}" in googleplay.*) ;; *) return 0 ;; esac
  printf '\033[0;31m[fail]\033[0m  %s\n' "This is Termux from Google Play." >&2
  cat >&2 <<GOOGLE_PLAY
        This installer can't work on
        it: Android blocks the programs
        it needs. Nothing was changed.

  Two ways to get Claude Code:

  1. Keep this Termux and run Claude
     Code in Ubuntu (Path B):
     $CC_REPO_URL/blob/main/docs/install.md#path-b-proot-distro-ubuntu

  2. Switch to Termux from F-Droid or
     GitHub, then run this installer
     again. How to switch safely:
     $CC_REPO_URL/blob/main/docs/troubleshooting.md#termux-from-google-play-has-issues

GOOGLE_PLAY
  exit 1
}

# Where answers come from. A terminal on stdin is used directly. When the
# script runs from a file (bash install.sh), piped answers are intended and
# used: that is how automation answers. When the script itself arrives on
# stdin (curl ... | bash), stdin is the script, so answers come from /dev/tty
# and script text is never taken as an answer. No terminal then means stop.
cc_prompt_input(){
  local main="${BASH_SOURCE[${#BASH_SOURCE[@]}-1]}"
  if [ -t 0 ]; then CC_IN=0; return 0; fi
  if [ "${#BASH_SOURCE[@]}" -gt 1 ] && [ -f "$main" ]; then CC_IN=0; return 0; fi
  if { exec 3</dev/tty; } 2>/dev/null; then CC_IN=3; return 0; fi
  return 1
}
cc_cancelled(){ echo; info "Cancelled. Nothing was changed."; exit 130; }

# cc_ask VAR "Question?" HELP_FUNCTION
# Sets VAR to y or n. There is no default: Enter alone asks again, so nothing is
# installed or changed without a typed answer. ? h help show HELP_FUNCTION and
# ask again, anything else asks again. Ctrl+C or closed input cancels (exit 130);
# it is never taken as yes. The caller's own INT trap is restored afterwards.
cc_ask(){
  local var=$1 question=$2 helpfn=$3 answer old_int
  old_int="$(trap -p INT)"
  trap cc_cancelled INT
  while :; do
    printf '%s [y/n/?] ' "$question"
    IFS= read -r answer <&"${CC_IN:-0}" || cc_cancelled
    answer="${answer#"${answer%%[![:space:]]*}"}"
    answer="${answer%"${answer##*[![:space:]]}"}"
    case "${answer,,}" in
      y|yes) answer=y ;;
      n|no) answer=n ;;
      '?'|h|help) echo; "$helpfn"; echo; continue ;;
      '') printf '  Answer y or n, or ? for details.\n'; continue ;;
      *) printf "  Answer y, n or ? (got '%s').\n" "$answer"; continue ;;
    esac
    break
  done
  if [ -n "$old_int" ]; then eval "$old_int"; else trap - INT; fi
  printf -v "$var" '%s' "$answer"
}

cc_help_dev(){
  cat <<'HELP'
  Developer tools, 15 packages:

  Code: git, gh, make, clang, python
  Downloads: wget
  Files: tree, file, xxd, bat
  PDFs: poppler (pdftotext, pdftoppm)
  Terminal: tmux, htop, fzf
  Remote: openssh (no server is
    started)

  No: nothing extra is installed, and
  tools you already have are kept.
HELP
}
cc_help_api(){
  cat <<'HELP'
  termux-api adds commands such as
  termux-sms-send, termux-location,
  termux-camera-photo and
  termux-clipboard-get.

  They work only after you install
  the Termux:API app from the same
  source as Termux, and allow each
  permission Android asks for. From
  then on, anything you run in
  Termux, Claude included, can use
  them without asking you again.

  The fingerprint gate add-on needs
  it. Add it later with:
    pkg install termux-api
HELP
}
cc_help_running(){
  cat <<'HELP'
  Android can kill a heavy install
  when memory runs low, and Claude
  running at the same time makes
  that more likely. A plain Termux
  session is safer.
HELP
}

# What always happens, the two optional questions, then the plan.
cc_choose_extras(){
  cat <<'AUTO'
  Always installed, because Claude
  Code needs them: package updates,
  curl, jq, which, termux-exec,
  coreutils, tar, gzip and the glibc
  runtime.

  Your package config files are kept.

Q1. Developer tools?

  The commands Claude reaches for:
  git, gh, python, make, clang, PDF
  reading, tmux and more.
  15 packages.

AUTO
  cc_ask CC_WANT_DEV "Install developer tools?" cc_help_dev
  cat <<'API'

Q2. Termux:API commands?

  Lets Claude, and any script in
  Termux, use phone features: SMS,
  calls, location, camera, clipboard,
  notifications, sensors.

  Needs the separate Termux:API app
  and the permissions you grant it.
  Most people don't need it.

API
  cc_ask CC_WANT_API "Install Termux:API commands?" cc_help_api
  printf '\nSetup plan\n'
  printf '  Claude Code: %s\n' "${CC_INSTALL_VERSION:-latest release}"
  if [ "${CC_USE_INSTALLED_PREREQUISITES:-0}" = 1 ]; then
    printf '  Required packages: already installed, not updated\n'
  fi
  printf '  Developer tools: %s\n' "$([ "$CC_WANT_DEV" = y ] && echo yes || echo no)"
  printf '  Termux:API commands: %s\n' "$([ "$CC_WANT_API" = y ] && echo yes || echo no)"
  printf '  Package configs: kept\n\n'
}

# cc_extra_set NAME "PACKAGES" -> prints installed / already installed / FAILED
cc_extra_set(){
  local label=$1 pkgs=$2 p missing=0
  for p in $pkgs; do
    [ "$(dpkg-query -W -f='${Status}' "$p" 2>/dev/null || true)" = 'install ok installed' ] || { missing=1; break; }
  done
  if [ "$missing" = 0 ]; then echo "already installed"; return 0; fi
  info "installing $label" >&2
  # shellcheck disable=SC2086  # word splitting of the package list is intended
  if apt-get install $APT_OPTS $pkgs >/dev/null; then echo installed; else echo FAILED; fi
}
# Installs what was chosen. A failed set is recorded, never fatal: Claude Code
# is already installed by now, and the other set is still attempted.
cc_install_extras(){
  CC_DEV_RESULT=skipped; CC_API_RESULT=skipped
  if [ "${CC_WANT_DEV:-n}" = y ]; then CC_DEV_RESULT="$(cc_extra_set "developer tools (the longest step)" "$CC_DEV_PKGS")"; fi
  if [ "${CC_WANT_API:-n}" = y ]; then CC_API_RESULT="$(cc_extra_set "Termux:API commands" "$CC_API_PKGS")"; fi
}
# Prints one line per choice and a retry command for each failure. Returns 1
# when a requested set failed, so the caller can end with a nonzero status.
cc_extras_summary(){
  printf '  Developer tools: %s\n' "$CC_DEV_RESULT"
  printf '  Termux:API commands: %s\n' "$CC_API_RESULT"
  local failed=0
  if [ "$CC_DEV_RESULT" = FAILED ]; then
    failed=1
    # One line, so it can be copied and pasted whole; the screen wraps it.
    printf '\n  To retry the developer tools:\n    pkg install %s\n' "$CC_DEV_PKGS"
  fi
  if [ "$CC_API_RESULT" = FAILED ]; then
    failed=1
    printf '\n  To retry the Termux:API commands:\n    pkg install %s\n' "$CC_API_PKGS"
  fi
  return "$failed"
}
cc_repo_pointer(){
  printf '  Guides, troubleshooting, updates:\n  %s\n\n' "$CC_REPO_URL"
}
# The ending's heading when an optional set failed, counted so two failures
# are not reported as one.
cc_partial_heading(){
  local n=0
  [ "$CC_DEV_RESULT" = FAILED ] && n=$((n+1))
  [ "$CC_API_RESULT" = FAILED ] && n=$((n+1))
  if [ "$n" -ge 2 ]; then
    printf 'Claude Code is ready, but two\noptional steps failed.\n'
  else
    printf 'Claude Code is ready, but one\noptional step failed.\n'
  fi
}

# Back up settings.json before a merge, under a name that never replaces an
# earlier backup. A linked file is backed up by content; a link that points
# nowhere cannot be, so the backup fails. Prints the path and keeps it in
# CC_SETTINGS_BACKUP ("none" when there was no file or link).
cc_backup_settings(){
  local sf=$1 base dest n=1
  CC_SETTINGS_BACKUP=''
  if [ ! -e "$sf" ] && [ ! -L "$sf" ]; then CC_SETTINGS_BACKUP=none; return 0; fi
  base="$sf.bak-$(date +%Y%m%d-%H%M%S)"
  dest=$base
  # Reserve the name atomically (noclobber), so overlapping runs never share it.
  until ( set -C; : > "$dest" ) 2>/dev/null; do
    { [ -e "$dest" ] || [ -L "$dest" ]; } && [ "$n" -le 1000 ] || return 1
    dest="$base.$n"; n=$((n+1))
  done
  cp -pL "$sf" "$dest" 2>/dev/null || { rm -f "$dest"; return 1; }
  CC_SETTINGS_BACKUP=$dest
  ok "settings backed up:"
  printf '        %s\n' "${dest/#"$HOME"/\~}"
}

# Put settings.json back as it was before this run merged it. Used when the
# new launcher is not published, so the existing launcher keeps its settings.
cc_restore_settings(){
  local sf=$1 target=$1 temp=''
  case "${CC_SETTINGS_BACKUP:-}" in
    '') return 0 ;;
    none)
      rm -f "$target" && return 0
      warn "could not remove the settings.json this run created: $target"
      return 1 ;;
  esac
  if { [ ! -L "$sf" ] || target="$(realpath -e "$sf" 2>/dev/null)"; } &&
    temp="$(mktemp "$(dirname "$target")/.cc-settings.XXXXXX")" &&
    cp -p "$CC_SETTINGS_BACKUP" "$temp" && mv -f "$temp" "$target"; then
    return 0
  fi
  [ -z "$temp" ] || rm -f "$temp"
  warn "could not put settings.json back; the copy from before is at $CC_SETTINGS_BACKUP"
  return 1
}

# The exit trap until the install is committed: on any failure, undo the
# helper link and put settings.json back, and say what happened to it.
cc_undo_uncommitted(){
  [ "${CC_NATIVE_COMMITTED:-0}" != 1 ] || return 0
  cc_rollback_native_runtime || true
  [ -n "${CC_SETTINGS_BACKUP:-}" ] || return 0
  if cc_restore_settings "${SF:?}"; then info "settings.json put back as it was before this run"; fi
  CC_SETTINGS_BACKUP=''
}
# Nothing is committed, and nothing to undo until this run changes the helper
# link or backs up settings.json, whatever the environment says.
CC_NATIVE_COMMITTED=0
CC_NATIVE_PENDING_LINK=''
CC_NATIVE_PREVIOUS_LINK=''
CC_SETTINGS_BACKUP=''

# Download a release with progress on a terminal. Fail on a stall (under
# 1 KB/s for 60 s) instead of a total time cap, so a slow but moving download
# can finish. The partial file is removed on any failure.
cc_fetch_release(){
  local url=$1 out=$2 rc=0 progress=-s
  [ -t 2 ] && progress=--progress-bar
  curl -fSL "$progress" --connect-timeout 30 --speed-limit 1024 --speed-time 60 "$url" -o "$out" || rc=$?
  [ "$rc" = 0 ] && return 0
  rm -f "$out"
  [ "$rc" = 28 ] && fail "The download timed out (no connection, or under 1 KB/s for 60 s). Nothing was replaced. Check the connection and re-run."
  fail "binary download failed"
}

# Run the new launcher ($WRAPPER) with --version before it is published, not
# whichever claude comes first on PATH. The launcher skips its daily update
# check for this one call and leaves the update schedule alone. It writes its
# version records into a private copy, so the existing launcher's records stay
# as they are until cc_keep_records runs after publication. Sets VER to the
# output.
cc_final_check(){
  local f rc=0
  # A copy left by an earlier interrupted run is never used again.
  rm -rf "${VERSIONS_DIR:?}"/.cc-records.* 2>/dev/null || true
  CC_RECORDS_SAVED="$(mktemp -d "$VERSIONS_DIR/.cc-records.XXXXXX")" || fail "could not copy the version records in $VERSIONS_DIR"
  for f in .verified .blocklist; do
    [ ! -f "$VERSIONS_DIR/$f" ] || cp -p "$VERSIONS_DIR/$f" "$CC_RECORDS_SAVED/$f" ||
      { rm -rf "$CC_RECORDS_SAVED"; fail "could not copy the version records in $VERSIONS_DIR"; }
  done
  VER="$(CC_SKIP_UPDATE_CHECK=1 CC_RECORDS_DIR="$CC_RECORDS_SAVED" "${WRAPPER:?}" --version 2>&1)" || rc=$?
  if [ "$rc" -ne 0 ]; then rm -rf "$CC_RECORDS_SAVED" || true; CC_RECORDS_SAVED=''; fi
  return "$rc"
}

# After the new launcher is published, keep the records from its check: its
# verdict, and any version it blocked. If this fails, the next launch tests
# again.
cc_keep_records(){
  local saved="${CC_RECORDS_SAVED:-}" failed=0
  [ -n "$saved" ] && [ -d "$saved" ] || return 0
  if [ -f "$saved/.verified" ]; then mv -f "$saved/.verified" "$VERSIONS_DIR/.verified" || failed=1; fi
  if [ -f "$saved/.blocklist" ]; then
    touch "$VERSIONS_DIR/.blocklist" || failed=1
    grep -vxF -f "$VERSIONS_DIR/.blocklist" "$saved/.blocklist" >> "$VERSIONS_DIR/.blocklist" || [ "$?" = 1 ] || failed=1
  fi
  rm -rf "$saved" || failed=1
  CC_RECORDS_SAVED=''
  [ "$failed" = 0 ]
}

# Other ways to run Claude Code, shown when it cannot start on this phone.
cc_other_paths(){
  info "Other ways to run Claude Code on this phone:"
  info "  Path B, Ubuntu in proot-distro: https://github.com/ferrumclaudepilgrim/claude-code-android/blob/main/docs/install.md#path-b-proot-distro-ubuntu"
  info "  Legacy pinned Claude Code 2.1.112: https://github.com/ferrumclaudepilgrim/claude-code-android/blob/main/install-pinned.sh"
}

# After the optional packages, run claude again, so the version reported at
# the end is the phone's state now. Sets VER.
cc_recheck_after_extras(){
  local rc=0
  [ "${CC_EXTRAS_ASKED:-0}" = 1 ] || return 0
  VER="$(CC_SKIP_UPDATE_CHECK=1 "${WRAPPER:?}" --version 2>&1)" || rc=$?
  [ "$rc" -eq 0 ] && return 0
  cc_other_paths
  fail "Claude Code did not start after the optional package step: $VER"
}
# SYNC:END prompts

# --- Preflight ---
if [ -z "${PREFIX:-}" ]; then
  fail "PREFIX unset. Run this inside native Termux, not adb shell or proot."
fi
if [ "$PREFIX" != "/data/data/com.termux/files/usr" ]; then
  fail "This runs in native Termux only (PREFIX is $PREFIX). Path B/C installs do not need it."
fi
if [ "$(uname -m)" != "aarch64" ]; then
  fail "aarch64 only. uname -m reports: $(uname -m)"
fi
case "${CC_USE_INSTALLED_PREREQUISITES:-0}" in 0|1) ;; *) fail "CC_USE_INSTALLED_PREREQUISITES must be 0 or 1" ;; esac
if [ -n "${CC_INSTALL_VERSION:-}" ] && ! printf '%s' "$CC_INSTALL_VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  fail "CC_INSTALL_VERSION must be an exact release version (for example 2.1.319)"
fi
cc_native_paths
# Validate HOME before any path operation derives from it. Every destructive
# target must rest on a verified base path, never an assumption.
if [ -z "${HOME:-}" ] || [ ! -d "$HOME" ]; then
  fail "HOME is unset or not a directory; refusing to run."
fi

cc_refuse_google_play

# No live claude session: replacing the binary under a running session corrupts it.
RUNNING="$( { pgrep -x claude; pgrep -f '@anthropic-ai/claude-code'; } 2>/dev/null | sort -un | grep -vw "$$" | grep -vw "${PPID:-0}" | tr '\n' ' ' || true )"
if [ -n "${RUNNING// /}" ]; then
  fail "claude appears to be running (PIDs: $RUNNING). Close all claude sessions, then re-run."
fi

# Answers come from the terminal (see cc_prompt_input).
cc_prompt_input || fail "No terminal to answer on. Run it in Termux: bash migrate.sh"

# A live proot session: the package-upgrade step can update proot packages under it.
cc_help_proot(){
  cat <<'HELP'
  The package upgrade can replace
  proot files while a proot session
  is using them, which can break that
  session. Closing it first is safer.
HELP
}
if pgrep -x proot >/dev/null 2>&1; then
  warn "A proot session is running. The package-upgrade step can update proot packages underneath it."
  cc_ask PR "Continue anyway?" cc_help_proot
  [ "$PR" = y ] || fail "Aborted. Close the proot session and re-run."
fi

cat <<'BANNER'

  claude-code-android migration  (pinned v2.x  ->  current architecture)
  ======================================================================

  At each question, type y or n.
  ? explains it, Ctrl+C cancels.

BANNER

# --- Detect current install ---
NPM_PKG="$PREFIX/lib/node_modules/@anthropic-ai/claude-code"
BINLINK="$PREFIX/bin/claude"
VERSIONS_DIR="$HOME/.local/share/claude/versions"

state="foreign"
if [ -d "$VERSIONS_DIR" ] && ls "$VERSIONS_DIR"/*.*.* >/dev/null 2>&1 && [ -f "$BINLINK" ] && [ ! -L "$BINLINK" ]; then
  state="already_v29"
elif [ -d "$NPM_PKG" ]; then
  state="pinned"
elif [ -L "$BINLINK" ] && readlink "$BINLINK" | grep -q 'node_modules/@anthropic-ai/claude-code'; then
  state="pinned"
elif [ -d "$VERSIONS_DIR" ] && ls "$VERSIONS_DIR"/*.*.* >/dev/null 2>&1 && [ ! -e "$BINLINK" ]; then
  # Official native install: a versioned binary under ~/.local/share/claude with
  # a ~/.local/bin launcher, but no $PREFIX/bin wrapper and no npm package.
  # claude treats it as native; convert it to the wrapper in place, keeping data.
  state="native"
elif [ ! -e "$BINLINK" ] && [ ! -d "$NPM_PKG" ] && ! command -v claude >/dev/null 2>&1; then
  state="fresh"
fi

case "$state" in
  already_v29)
    ok "You already have this repo's native Path A launcher."
    info "The wrapper auto-updates. Force a check with: claude --update-now"
    info "To refresh the launcher itself (to recover from a crashing update or to"
    info "pick up launcher improvements), re-run install.sh; migrate.sh is only for"
    info "moving an older pinned npm install to it."
    trap - ERR
    exit 0
    ;;

  fresh)
    fail "No existing claude install found. This is the upgrade path; for a fresh install run install.sh."
    ;;
  foreign)
    warn "Found a 'claude' this migrator did not install:"
    if [ -e "$BINLINK" ]; then ls -l "$BINLINK" >&2; fi
    if command -v claude >/dev/null 2>&1; then warn "claude resolves to: $(command -v claude)"; fi
    fail "Refusing to touch an install I did not create. Remove it yourself then run install.sh, or open an issue."
    ;;
esac

# This read must not start an update before the questions.
OLD_VER="$(CC_SKIP_UPDATE_CHECK=1 claude --version 2>&1 | head -1 || echo unknown)"
if [ "$state" = native ]; then
  ok "Detected an official native install (reports: $OLD_VER). Converting it in place."
else
  ok "Detected pinned v2.x install (reports: $OLD_VER)."
fi
echo

# --- What always happens, the two optional questions, the plan ---
cc_choose_extras
CC_EXTRAS_ASKED=1

# --- Migration summary + explicit go ---
cat <<'SUMMARY'
This will:
  1. Back up ~/.claude, ~/.claude.json, and ~/.bashrc to a timestamped folder.
  2. Download, verify, and patch the latest claude linux-arm64 binary.
  3. Merge your settings.json, keeping your hooks and permissions
     (autoUpdates becomes false; env.LD_PRELOAD is set).
  4. Install the auto-updating wrapper as your claude command.
  5. Remove the old npm package, if present.

Preserved untouched: your chats/sessions, login, agents, hooks, skills, CLAUDE.md.
SUMMARY
cc_help_proceed(){
  cat <<'HELP'
  Your chats, login, agents, hooks,
  skills and CLAUDE.md are kept. The
  backup lets you undo the data side
  with restore.sh. The old npm
  package is removed only after the
  new version passes its start check.
HELP
}
cc_ask GO "Proceed?" cc_help_proceed
[ "$GO" = y ] || fail "Aborted by user. Nothing changed."
echo

# --- Backup (data first, before anything destructive) ---
STAMP="$(date -u +%Y%m%d-%H%M%S)"
BACKUP_DIR="$HOME/claude-migration-backup-$STAMP"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
info "backing up to $BACKUP_DIR"
if [ -e "$HOME/.claude" ]; then
  # No -h: preserve symlinks as symlinks (e.g. config symlinked into a repo),
  # so a restore re-creates the links rather than duplicating their targets.
  tar czf "$BACKUP_DIR/dot-claude.tgz" -C "$HOME" .claude || fail "backup of ~/.claude failed"
fi
if [ -e "$HOME/.claude.json" ]; then cp -a "$HOME/.claude.json" "$BACKUP_DIR/"; fi
if [ -e "$HOME/.bashrc" ]; then cp -a "$HOME/.bashrc" "$BACKUP_DIR/"; fi
{
  echo "pre-version: $OLD_VER"
  echo "bin: $(ls -l "$BINLINK" 2>&1)"
  echo "node: $(node -v 2>&1 || echo none)"
  echo "date_utc: $STAMP"
} > "$BACKUP_DIR/pre-state.txt"

cat > "$BACKUP_DIR/restore.sh" <<'RESTORE'
#!/data/data/com.termux/files/usr/bin/bash
# Restore the data captured before this migration.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
echo "Restoring ~/.claude, ~/.claude.json, ~/.bashrc from $here ..."
if [ -f "$here/dot-claude.tgz" ]; then
  # Verify the archive is readable BEFORE removing the live directory, so a
  # corrupt backup can never leave you with neither the old nor the backup.
  tar tzf "$here/dot-claude.tgz" >/dev/null 2>&1 || { echo "backup archive is unreadable; aborting restore to avoid data loss."; exit 1; }
  rm -rf "$HOME/.claude"
  tar xzf "$here/dot-claude.tgz" -C "$HOME"
fi
if [ -f "$here/.claude.json" ]; then cp -a "$here/.claude.json" "$HOME/.claude.json"; fi
if [ -f "$here/.bashrc" ]; then cp -a "$here/.bashrc" "$HOME/.bashrc"; fi
echo "Data restored. Your sessions and login are back regardless of which binary you run."
echo "To go back to pinned Claude Code 2.1.112 (optional), use the legacy pinned"
echo "installer, which also turns off updates:"
echo "  curl -fsSL https://raw.githubusercontent.com/ferrumclaudepilgrim/claude-code-android/main/install-pinned.sh -o install-pinned.sh"
echo "  bash install-pinned.sh"
RESTORE
chmod +x "$BACKUP_DIR/restore.sh"
ok "backup complete (restore: bash $BACKUP_DIR/restore.sh)"

# --- apt options: existing user, preserve their configs ---
export DEBIAN_FRONTEND=noninteractive
APT_OPTS="-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"

if [ "${CC_USE_INSTALLED_PREREQUISITES:-0}" = 1 ]; then
  cc_require_installed_prerequisites || fail "installed prerequisites are incomplete; no packages changed"
  ok "using installed prerequisites without package changes"
else
# Pin a Termux mirror if none is selected (only-if-missing; never overrides a
# working mirror), so the package step cannot stall on a mirror-selection prompt.
if [ ! -e "$PREFIX/etc/termux/chosen_mirrors" ] && [ -e "$PREFIX/etc/termux/mirrors/default" ]; then
  ln -sf "$PREFIX/etc/termux/mirrors/default" "$PREFIX/etc/termux/chosen_mirrors" 2>/dev/null || true
fi

# apt-get (not pkg/apt) for the scripted steps: apt-get has a stable CLI and
# does not print apt's "does not have a stable CLI interface" script warning.
info "apt-get update"
apt-get update $APT_OPTS >/dev/null || fail "apt-get update failed"
info "apt-get full-upgrade"
apt-get full-upgrade $APT_OPTS >/dev/null || fail "apt-get full-upgrade failed"
info "installing base packages"
apt-get install $APT_OPTS curl jq which termux-exec coreutils tar gzip >/dev/null || fail "base package install failed"

info "apt-get install glibc-repo"
apt-get install $APT_OPTS glibc-repo >/dev/null || fail "glibc-repo install failed"
apt-get update $APT_OPTS >/dev/null || fail "apt-get update after glibc-repo failed"
info "apt-get install glibc-runner patchelf-glibc (~50 MB)"
apt-get install $APT_OPTS glibc-runner patchelf-glibc >/dev/null || fail "glibc-runner install failed"

fi # installed-prerequisites mode

PATCHELF="$PREFIX/glibc/bin/patchelf"
GLIBC_LD="$PREFIX/glibc/lib/ld-linux-aarch64.so.1"
if [ ! -x "$PATCHELF" ]; then fail "patchelf not found at $PATCHELF"; fi
if [ ! -f "$GLIBC_LD" ]; then fail "glibc ld.so not found at $GLIBC_LD"; fi
ok "glibc-runner + patchelf ready"

cc_native_paths
trap 'cc_undo_uncommitted' EXIT
cc_install_native_runtime || fail "native execution components could not be installed; existing launcher retained"

# --- Resolve + stage the NEW binary (old install still intact at this point) ---
# SYNC:BEGIN resolve-download-patch (kept byte-identical to install.sh: checked by scripts/check-sync.sh)
if [ -n "${CC_INSTALL_VERSION:-}" ]; then
  LATEST="$CC_INSTALL_VERSION"
  info "using requested official release: $LATEST"
else
  info "resolving latest claude version from npm registry"
  LATEST="$(curl -fsSL --max-time 10 https://registry.npmjs.org/@anthropic-ai/claude-code/latest 2>/dev/null | jq -r .version 2>/dev/null)" || LATEST=''
fi
if [ -z "$LATEST" ] || [ "$LATEST" = "null" ]; then
  fail "could not query npm registry for the latest claude version"
fi
if ! printf '%s' "$LATEST" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  fail "not a Claude Code version number: $LATEST"
fi
ok "Claude Code version: $LATEST"

VERSIONS_DIR="$HOME/.local/share/claude/versions"
BINARY="$VERSIONS_DIR/$LATEST"
STAGED_BINARY="$BINARY.$$.tmp"
WRAPPER="$PREFIX/bin/claude"
mkdir -p "$VERSIONS_DIR" "$HOME/.claude"

DL_BASE="https://downloads.claude.ai/claude-code-releases/$LATEST"

info "downloading $LATEST linux-arm64 binary (~233 MB)"
cc_fetch_release "$DL_BASE/linux-arm64/claude" "$STAGED_BINARY"

info "verifying checksum against published manifest"
EXP="$(curl -fsSL --max-time 10 "$DL_BASE/manifest.json" 2>/dev/null | jq -er '.platforms["linux-arm64"].checksum' 2>/dev/null || true)"
ACT="$(sha256sum "$STAGED_BINARY" | cut -d' ' -f1)"
if [ -z "$EXP" ]; then
  rm -f "$STAGED_BINARY"
  fail "could not read checksum from manifest"
fi
if [ "$EXP" != "$ACT" ]; then
  rm -f "$STAGED_BINARY"
  fail "checksum mismatch: expected $EXP, got $ACT"
fi
ok "checksum verified"

chmod +x "$STAGED_BINARY"
LD_PRELOAD='' "$PATCHELF" --set-interpreter "$GLIBC_LD" "$STAGED_BINARY" \
  || { rm -f "$STAGED_BINARY"; fail "patchelf failed to set ELF interpreter"; }
# Candidate remains staged until initialization succeeds.
# SYNC:END resolve-download-patch
ok "binary patched"

# Probe the compiled handoff with isolated settings before publishing a launcher
# or removing a working pin. Only an actual exit zero is a healthy verdict.
info "testing the new Claude Code on this phone"
if smoke_test "$STAGED_BINARY"; then
  mv -f "$STAGED_BINARY" "$BINARY" || fail "could not save the new Claude Code binary"
  CONTEXT="$(cc_context "$BINARY")" || fail "could not identify the verified runtime"
  printf '%s\t%s\n' "$LATEST" "$CONTEXT" > "$VERSIONS_DIR/.verified"
  ok "startup check passed"
else
  ST_RC=$?
  rm -f "$STAGED_BINARY"
  cc_other_paths
  if [ "$ST_RC" -eq 1 ]; then
    fail "Claude Code $LATEST crashed during initialization; existing launcher/install retained"
  else
    fail "Claude Code $LATEST did not complete initialization successfully; existing launcher/install retained"
  fi
fi
# Claude's tool children need Termux execution support for portable scripts.
# The compiled helper replaces that Bionic preload before every glibc re-entry.
SF="$HOME/.claude/settings.json"
cc_backup_settings "$SF" || fail "Could not back up settings.json. It was not changed."
cc_merge_settings "$SF" || fail "settings.json could not be merged safely; existing file retained"
ok "settings.json merged (other keys kept; autoUpdates off, tool execution enabled)"
# --- Remove the old install (only after the new launcher is published) ---
# Called right after the launcher replaces npm's claude link, so a failure
# before that point leaves the pinned install working. The official native
# install has no npm package and no $PREFIX/bin symlink, so for state=native
# this whole block is a no-op.
cc_after_wrapper_commit() {
if [ "$state" = pinned ]; then
  info "removing the old pinned v2.x install"
  # npm is not run here: the launcher now holds npm's old bin path, and
  # 'npm uninstall' could delete it. A global package is just its folder.
  if [ -d "$NPM_PKG" ]; then chmod -R u+w "$NPM_PKG" 2>/dev/null || true; fi
  if [ -d "$NPM_PKG" ] || [ -L "$NPM_PKG" ]; then rm -rf "$NPM_PKG" 2>/dev/null || true; fi
  if [ -L "$BINLINK" ]; then
    case "$(readlink "$BINLINK")" in
      *node_modules/@anthropic-ai/claude-code*) rm -f "$BINLINK" ;;
    esac
  fi
  if [ -e "$NPM_PKG" ] || [ -L "$NPM_PKG" ]; then
    warn "The new launcher is installed. The old npm package folder is still at $NPM_PKG; it is safe to delete."
  else
    ok "old install removed"
  fi
else
  ok "no npm package to remove (native install)"
fi
}

# --- Wrapper at $PREFIX/bin/claude  (KEEP BYTE-IDENTICAL TO install.sh) ---
# SYNC:BEGIN wrapper-heredoc (standalone wrapper; checked by scripts/check-sync.sh)
WRAPPER_DEST="$WRAPPER"
WRAPPER="$(mktemp "$PREFIX/bin/.claude-wrapper.XXXXXX")" || fail "could not stage launcher"
cat > "$WRAPPER" <<EOF
#!/data/data/com.termux/files/usr/bin/bash
# claude-code-android $CCA_VERSION
CCA_VERSION="$CCA_VERSION"
# The shell owns update policy; the compiled helper preserves embedded argv[0].
VERSIONS_DIR="$VERSIONS_DIR"
PREFIX="$PREFIX"
GLIBC_LD="$GLIBC_LD"
LIBC_PATH="$LIBC_PATH"
PATCHELF="$PATCHELF"
NATIVE_LAUNCHER="$NATIVE_LAUNCHER"
NATIVE_SHIM="$NATIVE_SHIM"
TERMUX_EXEC="$TERMUX_EXEC"
RUNTIME_ID="$RUNTIME_ID"
NATIVE_LAUNCHER_SHA256="$NATIVE_LAUNCHER_SHA256"
NATIVE_SHIM_SHA256="$NATIVE_SHIM_SHA256"
STAMP="\$VERSIONS_DIR/.last-update-check"
# The installer's final check gives a private copy of the version records.
BLOCKLIST="\${CC_RECORDS_DIR:-\$VERSIONS_DIR}/.blocklist"
VERIFIED="\${CC_RECORDS_DIR:-\$VERSIONS_DIR}/.verified"
unset CC_RECORDS_DIR
RATE_LIMIT=86400

$(declare -f cc_native_ready cc_merge_settings cc_context smoke_test)

# claude --cca-version prints the claude-code-android release that wrote this
# launcher and exits, without starting Claude Code.
for a in "\$@"; do
  if [ "\$a" = --cca-version ]; then echo "claude-code-android \$CCA_VERSION"; exit 0; fi
done

if ! cc_native_ready; then
  echo '[claude] native execution components are missing or changed; rerun install.sh.' >&2
  exit 70
fi

retry_update_soon() {
  retry_at=\$(( \$(date +%s) - RATE_LIMIT + 3600 ))
  touch -d "@\$retry_at" "\$STAMP" 2>/dev/null || rm -f "\$STAMP"
}
record_verified() {
  local context
  context="\$(cc_context "\$2")" || return 1
  printf '%s\\t%s\\n' "\$1" "\$context" > "\$VERIFIED.\$\$.tmp" && mv -f "\$VERIFIED.\$\$.tmp" "\$VERIFIED"
}
is_blocked() {
  grep -qxF "\$(printf '%s\\t%s' "\$1" "\$2")" "\$BLOCKLIST" 2>/dev/null
}
record_blocked() {
  local context
  context="\$(cc_context "\$2")" || return 1
  printf '%s\\t%s\\n' "\$1" "\$context" >> "\$BLOCKLIST"
}

force_update=0
args=()
for a in "\$@"; do
  if [ "\$a" = --update-now ]; then force_update=1; else args+=("\$a"); fi
done
should_check=0
if [ "\$force_update" = 1 ] || [ ! -f "\$STAMP" ]; then
  should_check=1
else
  now=\$(date +%s)
  last=\$(stat -c%Y "\$STAMP" 2>/dev/null || echo 0)
  [ \$((now-last)) -ge "\$RATE_LIMIT" ] && should_check=1
fi
# The installer's final version check asks for no update on that one call.
# The flag is not passed on to Claude.
[ "\${CC_SKIP_UPDATE_CHECK:-}" = 1 ] && should_check=0
unset CC_SKIP_UPDATE_CHECK

# Status lines go only to a person at a terminal: 'claude -p', pipes and
# captured output stay as quiet as before.
cc_tell=0
if [ -t 1 ] && [ -t 2 ]; then cc_tell=1; fi
for a in "\${args[@]}"; do case "\$a" in -p|--print) cc_tell=0 ;; esac; done
cc_say() { [ "\$cc_tell" = 1 ] && printf '[claude] %s\\n' "\$1" >&2; return 0; }

if [ "\$should_check" = 1 ]; then
  LOCK="\$VERSIONS_DIR/.update.lock"
  if [ -d "\$LOCK" ]; then
    lock_age=\$(( \$(date +%s) - \$(stat -c%Y "\$LOCK" 2>/dev/null || echo 0) ))
    # A slow download has no total time limit, so an old lock can still belong
    # to a running updater. It is stale only when old and its updater is gone.
    lock_pid=\$(cat "\$LOCK/pid" 2>/dev/null || echo '')
    if [ "\$lock_age" -ge 900 ] && ! { [ -n "\$lock_pid" ] && kill -0 "\$lock_pid" 2>/dev/null; }; then
      rm -f "\$LOCK/pid"; rmdir "\$LOCK" 2>/dev/null
    fi
  fi
  # The update runs in a subshell so Ctrl+C skips it: the subshell removes its
  # partial download, schedules a retry in an hour and exits, and this launch
  # continues with the current version.
  trap ':' INT
  (
  tmp=''
  trap 'rm -f "\$tmp"; retry_update_soon; cc_say "update skipped, retry in 1h"; exit 130' INT
  if mkdir "\$LOCK" 2>/dev/null; then
    echo "\$BASHPID" > "\$LOCK/pid" 2>/dev/null || true
    trap 'rm -f "\$LOCK/pid"; rmdir "\$LOCK" 2>/dev/null || true' EXIT
    cc_say "update check (Ctrl+C skips)"
    cleanup_now=\$(date +%s 2>/dev/null || echo 0)
    for stale_tmp in "\$VERSIONS_DIR"/*.tmp; do
      [ -f "\$stale_tmp" ] && [ ! -L "\$stale_tmp" ] || continue
      stale_base=\$(basename "\$stale_tmp")
      printf '%s' "\$stale_base" | grep -qE '^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+\\.tmp\$' || continue
      stale_mtime=\$(stat -c%Y "\$stale_tmp" 2>/dev/null || echo 0)
      [ \$((cleanup_now-stale_mtime)) -gt 86400 ] && rm -f "\$stale_tmp"
    done
    touch "\$STAMP"
    latest=\$(curl -fsSL --max-time 5 https://registry.npmjs.org/@anthropic-ai/claude-code/latest 2>/dev/null | jq -r .version 2>/dev/null || echo '')
    if printf '%s' "\$latest" | grep -qE '^[0-9]+\\.[0-9]+\\.[0-9]+\$'; then
      new_bin="\$VERSIONS_DIR/\$latest"
      tmp="\$new_bin.\$\$.tmp"
      # A release that crashed here is remembered by its version alone and not
      # downloaded again; removing .blocklist allows a retry.
      if [ ! -e "\$new_bin" ] && [ ! -L "\$new_bin" ] && ! grep -qxF "\$latest" "\$BLOCKLIST" 2>/dev/null; then
        dl="https://downloads.claude.ai/claude-code-releases/\$latest"
        cc_say "downloading \$latest"
        # Fail on a stall (under 1 KB/s for 60 s), not on a total time cap, so
        # a slow but moving download can finish.
        dlrc=0
        if [ "\$cc_tell" = 1 ]; then
          curl -fL --progress-bar --connect-timeout 30 --speed-limit 1024 --speed-time 60 "\$dl/linux-arm64/claude" -o "\$tmp" || dlrc=\$?
        else
          curl -fsSL --connect-timeout 30 --speed-limit 1024 --speed-time 60 "\$dl/linux-arm64/claude" -o "\$tmp" 2>/dev/null || dlrc=\$?
        fi
        if [ "\$dlrc" = 0 ] && [ -s "\$tmp" ]; then
          cc_say "verifying \$latest"
          exp=\$(curl -fsSL --max-time 5 "\$dl/manifest.json" 2>/dev/null | jq -er '.platforms["linux-arm64"].checksum' 2>/dev/null || echo '')
          act=\$(sha256sum "\$tmp" 2>/dev/null | cut -d' ' -f1)
          if [ -z "\$exp" ] || [ "\$exp" != "\$act" ]; then
            rm -f "\$tmp"; retry_update_soon
            echo '[claude] update: release checksum unavailable or mismatched, using cached' >&2
          elif ! chmod +x "\$tmp" || ! LD_PRELOAD= "\$PATCHELF" --set-interpreter "\$GLIBC_LD" "\$tmp" 2>/dev/null; then
            rm -f "\$tmp"
            echo "[claude] update: patch failed on \$latest, using cached" >&2
          else
            cc_say "testing \$latest on this phone"
            smoke_test "\$tmp"; sc=\$?
            if [ "\$sc" -eq 0 ]; then
              # Keep the previous qualified payload for rollback. C coordinates
              # retention with live leases, so sessions keep their exact version.
              previous=\$(cut -f1 "\$VERIFIED" 2>/dev/null || echo '-')
              printf '%s' "\$previous" | grep -qE '^[0-9]+\\.[0-9]+\\.[0-9]+\$' || previous=-
              # The tested version is being put in place; Ctrl+C no longer skips it.
              trap '' INT
              if mv -n "\$tmp" "\$new_bin" && [ ! -e "\$tmp" ] && record_verified "\$latest" "\$new_bin"; then
                env LD_PRELOAD="\$TERMUX_EXEC" CC_NATIVE_MANAGE=1 "\$NATIVE_LAUNCHER" --cc-prune-state "\$VERSIONS_DIR" "\$latest" "\$previous" >/dev/null ||
                  echo '[claude] update: updated, but old versions could not be cleaned up' >&2
                cc_say "updated to \$latest"
              else
                rm -f "\$tmp"
                echo "[claude] update: could not install \$latest, keeping cached" >&2
              fi
            elif [ "\$sc" -eq 1 ]; then
              rm -f "\$tmp"
              printf '%s\\n' "\$latest" >> "\$BLOCKLIST"
              echo "[claude] update: \$latest crashes on launch, keeping cached" >&2
            else
              rm -f "\$tmp"
              echo "[claude] update: could not verify \$latest, keeping cached" >&2
            fi
          fi
        else
          rm -f "\$tmp"; retry_update_soon
          if [ "\$dlrc" = 28 ]; then
            echo '[claude] update: download timed out, using cached' >&2
          else
            echo '[claude] update: download incomplete, using cached' >&2
          fi
        fi
      elif [ ! -e "\$new_bin" ] && [ ! -L "\$new_bin" ]; then
        cc_say "skipping \$latest, which crashed on this phone"
      else
        cc_say "up to date (\$latest)"
      fi
    else
      retry_update_soon
      echo '[claude] update: could not query npm registry, using cached' >&2
    fi
    rm -f "\$LOCK/pid"; rmdir "\$LOCK" 2>/dev/null
    trap - EXIT
  fi
  ) || true
  trap - INT
fi

# A verdict is meaningful only for this runtime environment and payload identity.
# Legacy version-only cache/blocklist lines are ignored and re-evaluated safely.
verified=\$(cat "\$VERIFIED" 2>/dev/null || echo '')
bin=''
for cand in \$(ls -1 "\$VERSIONS_DIR" 2>/dev/null | grep -E '^[0-9]+\\.[0-9]+\\.[0-9]+\$' | sort -Vr); do
  cpath="\$VERSIONS_DIR/\$cand"
  [ -f "\$cpath" ] && [ ! -L "\$cpath" ] || continue
  context=\$(cc_context "\$cpath") || continue
  is_blocked "\$cand" "\$context" && continue
  if [ "\$verified" = "\$(printf '%s\\t%s' "\$cand" "\$context")" ]; then bin="\$cpath"; break; fi
  interp=\$(LD_PRELOAD= "\$PATCHELF" --print-interpreter "\$cpath" 2>/dev/null || echo unknown)
  if [ "\$interp" != "\$GLIBC_LD" ]; then
    if ! LD_PRELOAD= "\$PATCHELF" --set-interpreter "\$GLIBC_LD" "\$cpath" 2>/dev/null; then continue; fi
  fi
  # Same version, different context: Termux or a component changed underneath it.
  [ "\${verified%%[[:space:]]*}" = "\$cand" ] && cc_say "re-testing after Termux change"
  smoke_test "\$cpath"; sc=\$?
  if [ "\$sc" -eq 0 ]; then
    record_verified "\$cand" "\$cpath" || continue
    bin="\$cpath"; break
  elif [ "\$sc" -eq 1 ]; then
    record_blocked "\$cand" "\$cpath"
    echo "[claude] \$cand crashes in this environment; trying the previous version" >&2
  else
    echo "[claude] could not verify \$cand; trying the previous version" >&2
  fi
done
if [ -z "\$bin" ]; then
  echo '[claude] no verified working Claude Code version is available; rerun install.sh.' >&2
  exit 1
fi

export CC_NATIVE_PAYLOAD="\$bin" CC_NATIVE_STATE="\$VERSIONS_DIR"
unset CC_NATIVE_MANAGE
exec env LD_PRELOAD="\$TERMUX_EXEC" "\$NATIVE_LAUNCHER" "\${args[@]}"
EOF
bash -n "$WRAPPER" && chmod 755 "$WRAPPER" || { rm -f "$WRAPPER"; fail "could not prepare launcher"; }
# Test the new launcher before it replaces the existing one, so a launcher that
# cannot start Claude Code never becomes the claude command. From the rename to
# the commit, signals are ignored, so none can roll back under the new launcher.
cc_final_check || { rm -f "$WRAPPER" || true; cc_other_paths; fail "the new launcher could not start Claude Code, so it was not installed; any claude command you already had is unchanged: $VER"; }
trap '' INT TERM HUP
mv -Tf "$WRAPPER" "$WRAPPER_DEST" || { trap - INT TERM HUP; rm -f "$WRAPPER" || true; rm -rf "${CC_RECORDS_SAVED:-}" || true; fail "could not publish launcher"; }
WRAPPER="$WRAPPER_DEST"
CC_NATIVE_COMMITTED=1
trap - EXIT
trap - INT TERM HUP
cc_keep_records || true
# Anything replaced by the launcher is removed only after it is published.
if declare -F cc_after_wrapper_commit >/dev/null; then cc_after_wrapper_commit; fi
# A new installation already resolved and qualified this release. Start the
# daily update interval here so final verification cannot immediately drift to
# another version. A launcher-only refresh checks for a release once the
# launcher is published (install.sh, after the optional packages).
if [ "${REFRESH:-0}" != 1 ]; then
  touch "$VERSIONS_DIR/.last-update-check" || fail "could not record the successful release check"
fi
# SYNC:END wrapper-heredoc
chmod +x "$WRAPPER"
ok "wrapper installed at $WRAPPER"
# Record which claude-code-android release wrote this launcher (cat it to check).
CCA_VERSION_FILE="$HOME/.local/share/claude/.cca-version"
if printf '%s\n' "$CCA_VERSION" > "$CCA_VERSION_FILE" 2>/dev/null; then
  ok "claude-code-android $CCA_VERSION recorded in $CCA_VERSION_FILE"
else
  warn "could not write $CCA_VERSION_FILE"
fi

# --- Native-install launcher discovery ---
# Claude Code sees the binary under ~/.local/share/claude/versions, treats it as
# a native install, and expects a launcher at ~/.local/bin/claude with
# ~/.local/bin on PATH. Without them it prints "Native installation ... not in
# your PATH" notices at startup. Set both up the way claude's own message
# prescribes. The launcher points at this wrapper so every invocation still
# routes through it; ~/.local/bin is appended to PATH so $PREFIX/bin stays first.
mkdir -p "$HOME/.local/bin"
ln -sfn "$WRAPPER" "$HOME/.local/bin/claude"
if ! grep -Fq 'native-install launcher discovery' "$HOME/.bashrc" 2>/dev/null; then
  printf '\n# claude-code-android: native-install launcher discovery\nexport PATH="$PATH:$HOME/.local/bin"\n' >> "$HOME/.bashrc"
  ok "added ~/.local/bin to PATH in ~/.bashrc"
else
  ok "PATH already includes ~/.local/bin in ~/.bashrc"
fi

# Settings were merged before replacing the old install.

# --- Optional packages (the two questions) ---
if [ "${CC_EXTRAS_ASKED:-0}" = 1 ]; then cc_install_extras; fi
cc_recheck_after_extras

# --- Verify ---
hash -r 2>/dev/null || true
# VER comes from the launcher check, run again after any optional packages.
RES="$(command -v claude || true)"
if [ "$RES" != "$WRAPPER" ]; then warn "claude resolves to $RES (expected $WRAPPER)"; fi
# Count preserved sessions. Guard the directory: a claude that was installed
# but never launched has no projects/ yet, and under 'set -e' a bare ls on a
# missing path would abort the run at the very end (after the real work is done).
if [ -d "$HOME/.claude/projects" ]; then
  SESS="$(ls -1 "$HOME/.claude/projects" 2>/dev/null | wc -l | tr -d ' ')"
else
  SESS=0
fi
ok "claude --version: $VER"

# --- bashrc stale-line detection (suggest only; never auto-edit) ---
STALE="$(grep -nE 'DISABLE_AUTOUPDATER=1|claude-android|CLAUDE_CODE_USE_NATIVE_FILE_SEARCH=1' "$HOME/.bashrc" 2>/dev/null || true)"

trap - ERR
CC_EXTRAS_FAILED=0
CC_EXTRAS_LINES="$(cc_extras_summary)" || CC_EXTRAS_FAILED=1
if [ "$CC_EXTRAS_FAILED" = 1 ]; then
  CC_DONE_HEADING="$(cc_partial_heading)"
else
  CC_DONE_HEADING="Migration complete."
fi
cat <<DONE

$CC_DONE_HEADING

  Now on:    $VER
  Installer: claude-code-android $CCA_VERSION
  Wrapper:   $WRAPPER
  Binary:    $BINARY
  Sessions:  $SESS preserved
  Backup:    $BACKUP_DIR
             (restore anytime with: bash $BACKUP_DIR/restore.sh)

Your login and chats are intact. The wrapper auto-checks for a new claude
release once per day on launch. Force a check with: claude --update-now

$CC_EXTRAS_LINES

Open a new Termux session (so the updated PATH is active and startup is
warning-free), then type:

  claude

DONE
cc_repo_pointer

if [ -n "$STALE" ]; then
  cat <<NOTE
Optional cleanup: these old v2.x lines in ~/.bashrc are now harmless under
the current architecture and can be removed by hand if you like (leave anything else alone):
$STALE

NOTE
fi
[ "$CC_EXTRAS_FAILED" = 0 ] || exit 1
