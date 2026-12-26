# The pages no picture had shown yet, in light: pushed pages, then sheets.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
G="-previewPages YES -previewScope preview $N"
still warm 20 -previewTab 0 $N
for s in topups catpage ownership friendsum fuelcalc shops friendstatement storyentries applepay tng language market planpick reliefcat reliefpick chargewatch vehiclelist; do still x_$s 7 -previewScreen x_$s $G; done
stamp "unseen one over"
bash preview/publish.sh
for s in pricehidden pricechecks pricecheck hiddensubs claimmatch claimpick txshot credituse noticefriends pricealerts openprices barcode starday filtereditem ignored tripmap earlier; do still x_$s 7 -previewScreen x_$s $G; done
still x_settlelink 7 -previewScreen x_settlelink -previewSettled YES $G
stamp "unseen two over"
bash preview/publish.sh
for s in correct gplace place items restore category filter batch payqr paydetails allocateincome stockimport langpack marketlink networthitem networthedit reliefclaim warranty debtterms vehicle vehiclenew photo nextpayment receiptcompare claimeditor claimreceipt; do still x_$s 8 -previewScreen x_$s $G; done
for s in fuelcalc items place vehicle reliefclaim warranty networthitem; do still x_${s}_b 8 -previewScreen x_$s -previewScroll 640 $G; done
stamp "unseen three over"
bash preview/publish.sh
# The places changed since the last pictures.
for s in detail incomepage welcome stockstart stockpage priceitem inbox tngsetup autostatus billpage; do still y_$s 7 -previewScreen $s -previewCloud out $G; done
still y_overview 9 -previewTab 0 $N
still y_scrolled 9 -previewTab 0 -previewScroll 150 $N
stamp "changed places over"
bash preview/publish.sh
