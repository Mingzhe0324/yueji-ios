# Every page measured, first half
look light
clock 13
rm -rf /tmp/pages /tmp/layout.jsonl /tmp/audit.txt
cat > /tmp/pages.txt <<'X'
en audit
tab_overview|-previewTab 0
tab_tools|-previewTab 6
tab_friends|-previewTab 3
transfer|-previewScreen transfer
billnew|-previewScreen billnew
loan|-previewScreen loan
received|-previewScreen received
receivedallowance|-previewScreen receivedallowance
splitnew|-previewScreen splitnew
goalnew|-previewScreen goalnew
tripedit|-previewScreen tripedit
addaccount|-previewScreen addaccount
category|-previewScreen category
year|-previewScreen year
kinds|-previewScreen kinds
detail|-previewScreen detail
settings|-previewScreen settings
fuel|-previewScreen fuel
debts|-previewScreen debts
claims|-previewScreen claims
forecast|-previewScreen forecast
friend|-previewScreen friend
ben|-previewScreen ben
settleamy|-previewScreen settleamy
friendspending|-previewScreen friendspending
splits|-previewScreen splits
scan|-previewScreen scan
networth|-previewScreen networth
ai|-previewScreen ai
account|-previewScreen account
protect|-previewScreen protect
challenges|-previewScreen challenges
incoming|-previewScreen incoming
notice|-previewScreen notice
noticerefund|-previewScreen noticerefund
noticeloan|-previewScreen noticeloan
backupdetails|-previewScreen backupdetails
allocate|-previewScreen allocate
noticefriend|-previewScreen noticefriend
travel|-previewScreen travel
tripahead|-previewScreen tripahead
goal|-previewScreen goal
welcome|-previewScreen welcome
guidetopic|-previewScreen guidetopic
about|-previewScreen about
backups|-previewScreen backups
screenshots|-previewScreen screenshots
claimpage|-previewScreen claimpage
taxsum|-previewScreen taxsum
priceitem|-previewScreen priceitem
months|-previewScreen months
shortcuts|-previewScreen shortcuts
autostatus|-previewScreen autostatus
settled|-previewScreen settled
billpage|-previewScreen billpage -previewPages YES
statement|-previewScreen statement -previewPages YES
export|-previewScreen export -previewPages YES
refunds|-previewScreen refunds -previewPages YES
parked|-previewScreen parked -previewScope preview
invest|-previewScreen invest -previewScope preview
stockpage|-previewScreen stockpage -previewScope preview
stockcompare|-previewScreen stockcompare -previewScope preview
stockcover|-previewScreen stockcover -previewScope preview
stockchat|-previewScreen stockchat -previewScope preview
guides|-previewScreen guides -previewScope preview
cloud_failed|-previewScreen cloud -previewCloud failed
cloud_out|-previewScreen cloud -previewCloud out
cloudregister|-previewScreen cloudregister -previewCloud out
x_earlier|-previewScreen x_earlier
x_catpage|-previewScreen x_catpage
x_friendsum|-previewScreen x_friendsum
x_shops|-previewScreen x_shops
x_storyentries|-previewScreen x_storyentries
x_tng|-previewScreen x_tng
x_market|-previewScreen x_market
x_reliefcat|-previewScreen x_reliefcat
x_chargewatch|-previewScreen x_chargewatch
x_pricehidden|-previewScreen x_pricehidden
x_pricecheck|-previewScreen x_pricecheck
x_claimmatch|-previewScreen x_claimmatch
x_txshot|-previewScreen x_txshot
x_settlelink|-previewScreen x_settlelink
x_pricealerts|-previewScreen x_pricealerts
x_barcode|-previewScreen x_barcode
x_filtereditem|-previewScreen x_filtereditem
x_tripmap|-previewScreen x_tripmap
x_gplace|-previewScreen x_gplace
x_items|-previewScreen x_items
x_category|-previewScreen x_category
x_batch|-previewScreen x_batch
x_paydetails|-previewScreen x_paydetails
x_stockimport|-previewScreen x_stockimport
x_marketlink|-previewScreen x_marketlink
x_networthedit|-previewScreen x_networthedit
x_warranty|-previewScreen x_warranty
x_vehicle|-previewScreen x_vehicle
x_photo|-previewScreen x_photo
x_receiptcompare|-previewScreen x_receiptcompare
x_claimreceipt|-previewScreen x_claimreceipt
x_aicompare|-previewScreen x_aicompare
X
forms MotionWalk/testEveryPage
cp /tmp/layout.jsonl /tmp/audit.txt "$OUT/" 2>/dev/null
xcrun swiftc -O preview/ocr.swift -o /tmp/ocr > /tmp/ocr.log 2>&1 || head -20 /tmp/ocr.log > "$OUT/ocr_errors.txt"
/tmp/ocr /tmp/pages/*.png > "$OUT/ocr.txt" 2>&1
stamp "read $(ls /tmp/pages | wc -l | tr -d ' ') pictures"
# Only the pages something was found on come back as pictures.
( cut -d'|' -f1 "$OUT/ocr.txt"; awk -F'|' '$3 != "error" { print $1 "_" $2 }' "$OUT/audit.txt" ) | sort -u | head -150 | while read -r one; do
  [ -f "/tmp/pages/$one.png" ] && sips -Z 1050 -s format jpeg -s formatOptions 60 "/tmp/pages/$one.png" --out "$OUT/pg_$one.jpg" >/dev/null 2>&1
done
stamp "every page measured, first half"
bash preview/publish.sh
