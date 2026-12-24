# 1.92.0, final files: settling on one page with its tick, the amount that stays, quick entries by category; unit tests; the page in every look.
N="-festivalThemes NO"
look light
clock 13
still h_warm 7 -previewTab 0 $N
still h_settle 6 -previewScreen settle $N
still h_settleamy 6 -previewScreen settleamy $N
still h_guide 6 -previewScreen guidetopic -previewTopic repayment -previewStep 1 $N
bash preview/publish.sh
motion testSettleOnPage
motion testCarry
motion testNoticeRepayment
bash preview/publish.sh
units
bash preview/publish.sh
motion testIncome
motion testSplitOffer
bash preview/publish.sh
look dark
still h_settle_dark 6 -previewScreen settle $N
look light
size accessibility-extra-large
still h_settle_big 6 -previewScreen settle $N
size large
for l in ms zh-Hans; do
for s in settle settleamy receivedincome; do still h_${l}_$s 6 -previewScreen $s $N -appLanguage $l; done
done
bash preview/publish.sh
