# Every corner in the dark, part 2: entries, forms, settings, the moon's own pages, and the seldom seen ones.
look dark
clock 21
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
G="-previewPages YES -previewScope preview $N"
still warm 20 -previewTab 0 $N
for s in detail incomepage billpage claimpage claimlist bills recent filtered credits refunds duplicates screenshots scan scanned inbox tngsetup autostatus automation; do still k_$s 7 -previewScreen $s $G; done
for s in editor income transfer loan addaccount billnew goalnew tripnew trippick split settleentry received kinds paysplit; do still k_$s 8 -previewScreen $s $G; done
stamp "dark entries over"
bash preview/publish.sh
for s in settings notify looks about sky shortcuts categories protect backups backupdetails recovery ai welcome empty guide guides path moments milestone cheer; do still k_$s 7 -previewScreen $s -previewCloud in $G; done
for s in in conflict out; do still k_cloud_$s 7 -previewScreen cloud -previewCloud $s $N; done
stamp "dark settings over"
bash preview/publish.sh
for s in topups catpage ownership friendsum fuelcalc shops friendstatement applepay tng language market reliefcat chargewatch pricehidden pricechecks pricecheck claimmatch txshot credituse pricealerts openprices barcode starday tripmap; do still kx_$s 7 -previewScreen x_$s $G; done
for s in correct gplace place items restore category filter batch payqr paydetails allocateincome networthitem reliefclaim warranty debtterms vehicle nextpayment receiptcompare claimeditor claimreceipt; do still kx_$s 8 -previewScreen x_$s $G; done
stamp "dark unseen over"
bash preview/publish.sh
