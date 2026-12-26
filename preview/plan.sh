# The ledger's place per month; friends on a payment and a trip; chips under a field; every bank's tile; then all the unit tests.
look light
clock 13
rm -f motion.log
motion testKeptPlace
stamp "place looked at"
bash preview/publish.sh
again
look light
clock 13
for p in marks marks2 detail detailpaid detailback detailpart friend ben trip account x_correct transfer goalnew billnew splitnew loan settleentry fuel splits welcome; do still nw_$p 7 -previewScreen $p -previewPages YES; done
still nw_accounts 7 -previewTab 5 -previewPages YES
for p in detail detailpart detailpaid account goalnew; do still nz_$p 7 -previewScreen $p -appLanguage zh -previewPages YES; done
for p in detail detailpart detailpaid account goalnew; do still nm_$p 7 -previewScreen $p -appLanguage ms -previewPages YES; done
look dark
clock 21
for p in marks marks2 detailpart account addaccount; do still nd_$p 7 -previewScreen $p -previewPages YES; done
stamp "new pages over"
bash preview/publish.sh
look light
clock 13
units
stamp "all unit tests over"
bash preview/publish.sh
