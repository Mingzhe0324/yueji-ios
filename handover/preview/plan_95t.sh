# Does the chosen tab take the app's colour once its colour scheme isn't forced?
N="-festivalThemes NO"
look light
clock 13
still t_warm 7 -previewTab 0 $N
still t_over 6 -previewTab 0 $N
still t_accounts 6 -previewTab 5 $N
look dark
clock 21
still t_over_dark 6 -previewTab 0 $N
bash preview/publish.sh
