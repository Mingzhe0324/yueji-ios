# The entry form, entry details and the receipt page.
look light
clock 13
still a01_editor 5 -previewScreen editor
still a02_editor_more 5 -previewScreen editor -previewScroll 420
still a03_income 5 -previewScreen income
still a04_detail 5 -previewScreen detail
still a05_detail_items 5 -previewScreen detail2
still a06_loan 5 -previewScreen loan
look dark
still b01_editor 5 -previewScreen editor
still b02_detail 5 -previewScreen detail
look light
size accessibility-extra-large
still c01_editor 5 -previewScreen editor
still c02_income 5 -previewScreen income
still c03_detail 5 -previewScreen detail
size large
still d01_editor_ms 5 -previewScreen editor -appLanguage ms
still d02_editor_zh 5 -previewScreen editor -appLanguage zh-Hans


look light
still e01_friends_ax 5 -previewTab 3 -festivalThemes NO
still e02_receipt 5 -previewScreen scan
bash preview/publish.sh
forms
