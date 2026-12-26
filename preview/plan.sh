# The small buttons in rows, pressed one after another; the parking timer at the end of its paid time; how the pages look.
signed
look light
clock 13
rm -f motion.log
motion testSmallActions
stamp "small buttons pressed"
bash preview/publish.sh
motion testParkingOver
stamp "paid time ended"
bash preview/publish.sh
units MoneyPlanningTests
look light
clock 13
for p in x_ignored x_hiddensubs x_chargewatch x_pricealerts warranties tax priceitem x_shops incomepage categories friend settleentry x_barcode; do still sm_$p 8 -previewScreen $p; done
for p in x_chargewatch x_pricealerts warranties tax x_shops; do still zh_$p 8 -previewScreen $p -appLanguage zh; done
for p in x_chargewatch x_pricealerts warranties x_ignored; do still ms_$p 8 -previewScreen $p -appLanguage ms; done
look dark
clock 21
for p in x_chargewatch x_pricealerts warranties; do still dk_$p 8 -previewScreen $p; done
stamp "small pages over"
bash preview/publish.sh
