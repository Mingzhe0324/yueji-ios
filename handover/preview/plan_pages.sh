# Round 4: review, year, savings, health, claims, bills.
look light
clock 13
N="-festivalThemes NO"
still a1_friends 5 -previewTab 3 $N
still a4_chong 5 -previewScreen chong $N
still a7_settle 5 -previewScreen settle $N
still a9_review 5 -previewScreen settlereview $N
still a12_ai 5 -previewScreen ai $N
still d1_review 5 -previewScreen review $N
still d2_year 6 -previewScreen year $N
still d3_savings 5 -previewScreen savings $N
still d4_health 5 -previewScreen health $N
still d5_claims 5 -previewScreen claims $N
still d6_bills 5 -previewScreen bills $N
still d7_bills_low 6 -previewScreen bills -previewScroll 700 $N
look dark
still e1_review 5 -previewScreen review $N
still e2_health 5 -previewScreen health $N
still e3_bills 5 -previewScreen bills $N
look light
size accessibility-extra-large
still f1_review 5 -previewScreen review $N
still f2_health 5 -previewScreen health $N
still f3_bills 5 -previewScreen bills $N
still f4_savings 5 -previewScreen savings $N
size large
still d8_ledger 5 -previewTab 1 $N
look dark
still e4_ledger 5 -previewTab 1 $N
look light
size accessibility-extra-large
still f5_ledger 5 -previewTab 1 $N
size large
bash preview/publish.sh
units
