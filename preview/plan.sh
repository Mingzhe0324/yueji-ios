# Every page the last batches changed, in light; then all unit tests.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
G="-previewPages YES -previewScope preview $N"
still warm 20 -previewTab 0 $N
for s in ownership friendsum friendstatement language planpick reliefcat reliefpick catpage pricechecks pricecheck claimmatch pricealerts openprices tripmap category filter batch; do still a_$s 7 -previewScreen x_$s $G; done
still a_settlelink 7 -previewScreen x_settlelink -previewSettled YES $G
stamp "changed one over"
bash preview/publish.sh
for s in langpack stockimport networthitem networthedit vehicle vehiclenew gplace correct photo nextpayment receiptcompare claimeditor claimreceipt items; do still a_$s 8 -previewScreen x_$s $G; done
for s in items stockimport networthitem vehiclenew; do still a_${s}_b 8 -previewScreen x_$s -previewScroll 640 $G; done
for s in stockscan detail prices priceitem; do still a_$s 7 -previewScreen $s $G; done
still a_prices_b 8 -previewScreen prices -previewScroll 900 $G
still a_market 48 -previewScreen x_market $G
Z=2622
for s in report1 report2 tax1 tax2; do still a_$s 7 -previewScreen x_$s $G; done
Z=1050
still a_airesult 7 -previewScreen x_airesult $G
still a_airesult_b 7 -previewScreen x_airesult -previewScroll 640 $G
still a_overview 9 -previewTab 0 $N
stamp "changed two over"
bash preview/publish.sh
units
stamp "all units over"
bash preview/publish.sh
