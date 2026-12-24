# 1.88.0: income tiles, purpose tiles, notice pages after the fixes, then the form tests.
look light
clock 13
N="-festivalThemes NO"
for s in income incoming incomingrepay inbox recorded protect backup; do still a_$s 6 -previewScreen $s $N; done
still a_income_ms 5 -previewScreen income $N -appLanguage ms
still a_incoming_ms 5 -previewScreen incoming $N -appLanguage ms
look dark
for s in income incoming; do still b_$s 5 -previewScreen $s $N; done
look light
size accessibility-extra-large
for s in income incoming inbox protect; do still c_$s 5 -previewScreen $s $N; done
size large
bash preview/publish.sh
forms
