# poses.sh [N] [photos] : contrôle des poses sur N départs, puis photos des 8 pires dans /tmp/poses.png
cd "$(dirname "$0")/.."; G=/tmp/godot/Godot_v4.5-stable_linux.x86_64
N=${1:-150} timeout 560 $G --headless --fixed-fps 30 --path . -s res://tests/poses.gd </dev/null 2>&1 | grep -vE "^$|Godot E" | cut -c1-900 | tee /tmp/p.txt
[ -z "$2" ] && exit; [ "$2" = 1 ] && O=$(grep ^ONLY= /tmp/p.txt | cut -d= -f2) || O=$2; rm -f /tmp/pose_*
k=0; for o in $(echo $O | tr , ' '); do ONLY=$o timeout 60 xvfb-run -a -s "-screen 0 720x1280x24" $G --fixed-fps 30 --resolution 540x960 --path . -s res://tests/poses.gd </dev/null 2>&1 | grep -E -A3 "SCRIPT|raté"; mv /tmp/pose_0.png /tmp/pq_$k.png 2>/dev/null; k=$((k+1)); done
for n in 0 1 2 3 4 5 6 7; do mv /tmp/pq_$n.png /tmp/pose_$n.png 2>/dev/null; done
python3 -c "
from PIL import Image
import os
c=Image.new('RGB',(2160,1920))
for k in range(8):
  p='/tmp/pose_%d.png'%k
  if os.path.exists(p): c.paste(Image.open(p),(540*(k%4),960*(k//4)))
c.save('/tmp/poses.png'); c.resize((1440,1280)).save('/tmp/a.png')"
