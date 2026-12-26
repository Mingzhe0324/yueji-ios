# The pages used most, with very large text and on the smallest phone.
look light
clock 13
cat > /tmp/most.txt <<'X'
tab_overview|-previewTab 0
tab_ledger|-previewTab 1
tab_tools|-previewTab 6
tab_accounts|-previewTab 5
tab_friends|-previewTab 3
entrynew|-previewScreen entrynew
detail|-previewScreen detail
transfer|-previewScreen transfer
income|-previewScreen income
splitnew|-previewScreen splitnew
billnew|-previewScreen billnew
bills|-previewScreen bills
goalnew|-previewScreen goalnew
savings|-previewScreen savings
friend|-previewScreen friend
settleentry|-previewScreen settleentry
settle|-previewScreen settle
claims|-previewScreen claims
debts|-previewScreen debts
fuel|-previewScreen fuel
car|-previewScreen car
forecast|-previewScreen forecast
health|-previewScreen health
challenges|-previewScreen challenges
year|-previewScreen year
moons|-previewScreen moons
account|-previewScreen account
editaccount|-previewScreen editaccount
incoming|-previewScreen incoming
notice|-previewScreen notice
review|-previewScreen review -previewPages YES
tax|-previewScreen tax
warranties|-previewScreen warranties
shopping|-previewScreen shopping
prices|-previewScreen prices -previewScope preview
priceitem|-previewScreen priceitem
trip|-previewScreen trip
path|-previewScreen path
settings|-previewScreen settings
notify|-previewScreen notify
looks|-previewScreen looks
sky|-previewScreen sky
parking|-previewScreen parking -previewScope preview
x_chargewatch|-previewScreen x_chargewatch
x_pricealerts|-previewScreen x_pricealerts
x_ignored|-previewScreen x_ignored
x_shops|-previewScreen x_shops
categories|-previewScreen categories
X
measure() { # measure NAME WORDS
  rm -rf /tmp/pages /tmp/layout.jsonl /tmp/audit.txt; ( echo "en places"; cat /tmp/most.txt ) > /tmp/pages.txt
  rm -rf Forms.xcresult; forms MotionWalk/testEveryPage
  cp /tmp/layout.jsonl "$OUT/layout_$1.jsonl" 2>/dev/null
  for one in /tmp/pages/*.png; do sips -Z 700 -s format jpeg -s formatOptions 55 "$one" --out "$OUT/$1_$(basename "$one" .png).jpg" >/dev/null 2>&1; done
  stamp "$2"; bash preview/publish.sh
}
size accessibility-large
measure ax "very large text over"
size large
phone "iPhone SE (3rd generation)"
look light
clock 13
measure se "smallest phone over"
