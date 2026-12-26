# Every page measured in one language, without Apple's audit: where each word stands, and a small picture of each page.
look light
clock 13
rm -rf /tmp/pages /tmp/layout.jsonl /tmp/audit.txt
cat > /tmp/pages.txt <<'X'
en places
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
tab_ledger|-previewTab 1
tab_accounts|-previewTab 5
entrynew|-previewScreen entrynew
transferedit|-previewScreen transferedit
income|-previewScreen income
settleentry|-previewScreen settleentry
receivedincome|-previewScreen receivedincome
split|-previewScreen split
paysplit|-previewScreen paysplit
tripnew|-previewScreen tripnew
trippick|-previewScreen trippick
editaccount|-previewScreen editaccount
categories|-previewScreen categories
savings|-previewScreen savings
health|-previewScreen health
detail2|-previewScreen detail2
moons|-previewScreen moons
upcoming|-previewScreen upcoming
warranties|-previewScreen warranties
bills|-previewScreen bills
tax|-previewScreen tax
chong|-previewScreen chong
settle|-previewScreen settle
settlereview|-previewScreen settlereview
refund|-previewScreen refund
repay|-previewScreen repay
scanned|-previewScreen scanned
car|-previewScreen car
notify|-previewScreen notify
backup|-previewScreen backup
recovery|-previewScreen recovery
inbox|-previewScreen inbox
incomingrepay|-previewScreen incomingrepay
noticeincome|-previewScreen noticeincome
noticetwice|-previewScreen noticetwice
rates|-previewScreen rates
recorded|-previewScreen recorded
netsettle|-previewScreen netsettle
shopping|-previewScreen shopping
trip|-previewScreen trip
tripempty|-previewScreen tripempty
path|-previewScreen path
guide|-previewScreen guide
returnmoney|-previewScreen returnmoney
looks|-previewScreen looks
duplicates|-previewScreen duplicates
automation|-previewScreen automation
incomepage|-previewScreen incomepage
pricescan|-previewScreen pricescan
budgetsaved|-previewScreen budgetsaved
sky|-previewScreen sky
filtered|-previewScreen filtered
tngsetup|-previewScreen tngsetup
review|-previewScreen review -previewPages YES
recent|-previewScreen recent -previewPages YES
credits|-previewScreen credits -previewPages YES
compare|-previewScreen compare -previewPages YES
parking|-previewScreen parking -previewScope preview
parkdetail|-previewScreen parkdetail -previewScope preview
stock|-previewScreen stock -previewScope preview
stockstart|-previewScreen stockstart -previewScope preview
stockhistory|-previewScreen stockhistory -previewScope preview
stockscan|-previewScreen stockscan -previewScope preview
prices|-previewScreen prices -previewScope preview
cloud_in|-previewScreen cloud -previewCloud in
cloud_conflict|-previewScreen cloud -previewCloud conflict
cloudpassword|-previewScreen cloudpassword -previewCloud in
moments|-previewScreen moments -previewRun 88
x_topups|-previewScreen x_topups
x_ownership|-previewScreen x_ownership
x_fuelcalc|-previewScreen x_fuelcalc
x_friendstatement|-previewScreen x_friendstatement
x_applepay|-previewScreen x_applepay
x_language|-previewScreen x_language
x_planpick|-previewScreen x_planpick
x_reliefpick|-previewScreen x_reliefpick
x_vehiclelist|-previewScreen x_vehiclelist
x_pricechecks|-previewScreen x_pricechecks
x_hiddensubs|-previewScreen x_hiddensubs
x_claimpick|-previewScreen x_claimpick
x_credituse|-previewScreen x_credituse
x_noticefriends|-previewScreen x_noticefriends
x_openprices|-previewScreen x_openprices
x_starday|-previewScreen x_starday
x_ignored|-previewScreen x_ignored
x_correct|-previewScreen x_correct
x_place|-previewScreen x_place
x_restore|-previewScreen x_restore
x_filter|-previewScreen x_filter
x_payqr|-previewScreen x_payqr
x_allocateincome|-previewScreen x_allocateincome
x_langpack|-previewScreen x_langpack
x_networthitem|-previewScreen x_networthitem
x_reliefclaim|-previewScreen x_reliefclaim
x_debtterms|-previewScreen x_debtterms
x_vehiclenew|-previewScreen x_vehiclenew
x_nextpayment|-previewScreen x_nextpayment
x_claimeditor|-previewScreen x_claimeditor
x_airesult|-previewScreen x_airesult
X
forms MotionWalk/testEveryPage
cp /tmp/layout.jsonl /tmp/audit.txt "$OUT/" 2>/dev/null
for one in /tmp/pages/*.png; do sips -Z 640 -s format jpeg -s formatOptions 50 "$one" --out "$OUT/pg_$(basename "$one" .png).jpg" >/dev/null 2>&1; done
stamp "all of them measured"
bash preview/publish.sh
