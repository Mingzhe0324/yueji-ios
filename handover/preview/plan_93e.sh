# 1.93.0, final files: the new pages dark, large and in the other languages, then the form tests.
N="-festivalThemes NO"
clock 13
look dark
for s in kinds savings bills; do still o_dark_$s 6 -previewScreen $s $N; done
look light
size accessibility-extra-large
for s in kinds savings bills; do still o_big_$s 6 -previewScreen $s $N; done
size large
for l in ms zh-Hans; do for s in kinds savings bills; do still o_${l}_$s 6 -previewScreen $s $N -appLanguage $l; done; done
bash preview/publish.sh
forms
