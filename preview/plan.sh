# 2.3.0's second pass: the account in every state, and the pages seldom seen.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+"
still warm 16 -previewTab 0 $N -previewCloud in
for s in in waiting failed conflict busy out code off; do still cloud_$s 9 -previewScreen cloud -previewCloud $s $N; done
still cloud_password 9 -previewScreen cloudpassword -previewCloud in $N
still cloud_register 9 -previewScreen cloudregister -previewCloud out $N
still settings_in 9 -previewScreen settings -previewCloud in $N
still settings_out 9 -previewScreen settings -previewCloud out $N
stamp "account over"
bash preview/publish.sh
for s in review year category compare export billpage billsask recent filtered credits autostatus tngsetup statement refunds settled detail detail2 claimpage savings goal backups protect inbox notice noticeincome recorded travel parking friend; do still $s 9 -previewScreen $s -previewPages YES $N; done
still statement_low 9 -previewScreen statement -previewPages YES -previewScroll 900 $N
still review_low 9 -previewScreen review -previewScroll 700 $N
still review_end 9 -previewScreen review -previewScroll 1600 $N
still billpage_low 9 -previewScreen billpage -previewScroll 700 $N
stamp "pages over"
bash preview/publish.sh
P="-previewScope preview"
for s in stockpage stockcompare stockhistory stockcover stockscan stockstart; do still $s 9 -previewScreen $s $P $N; done
still stock_running 9 -previewScreen stockpage -previewRunning YES $P $N
still stock_refused 9 -previewScreen stockpage -previewRefused YES $P $N
stamp "stocks over"
bash preview/publish.sh
units
stamp "units over"
bash preview/publish.sh
look dark
for s in in failed conflict out; do still dark_cloud_$s 9 -previewScreen cloud -previewCloud $s $N; done
for s in review billpage recent statement credits stockpage export; do still dark_$s 9 -previewScreen $s -previewPages YES $P $N; done
stamp "dark over"
bash preview/publish.sh
look light
for l in zh ms; do
  for s in in failed conflict out; do still ${l}_cloud_$s 9 -previewScreen cloud -previewCloud $s -appLanguage $l $N; done
  for s in review billpage recent statement credits stockpage export compare; do still ${l}_$s 9 -previewScreen $s -previewPages YES -appLanguage $l $P $N; done
done
stamp "languages over"
bash preview/publish.sh
size accessibility-extra-large
for s in in conflict out; do still x_cloud_$s 9 -previewScreen cloud -previewCloud $s $N; done
for s in review billpage recent statement credits stockpage export compare; do still x_$s 9 -previewScreen $s -previewPages YES $P $N; done
stamp "large over"
bash preview/publish.sh
