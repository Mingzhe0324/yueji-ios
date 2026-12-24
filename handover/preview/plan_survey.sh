# Pages not looked at yet, as they are, then the new pages in Malay and Chinese, then the empty app.
look light
clock 13
N="-festivalThemes NO"
for s in backup protect recovery challenges inbox incoming incomingrepay notice noticeincome netsettle; do still a_$s 5 -previewScreen $s $N; done
bash preview/publish.sh
for l in ms zh-Hans; do
for t in 0 1 6 5 3; do still b_${l}_tab$t 5 -previewTab $t $N -appLanguage $l; done
for s in editor income chong settle settlereview refund friendspending review year health savings claims bills forecast tax car networth; do still b_${l}_$s 5 -previewScreen $s $N -appLanguage $l; done
bash preview/publish.sh
done
E="-screenshotSample NO"
for t in 0 1 6 5 3; do still c_tab$t 5 -previewTab $t $N $E; done
for s in challenges savings bills claims review year forecast; do still c_$s 5 -previewScreen $s $N $E; done
bash preview/publish.sh
