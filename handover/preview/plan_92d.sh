# 1.92.0, third build: closer cards in the forms, a repayment on one page, one tap less for a notice; then the unit tests.
N="-festivalThemes NO"
look light
clock 13
motion testTypeMenu
bash preview/publish.sh
still g_warm 7 -previewTab 0 $N
still g_entry 7 -previewScreen entrynew $N
still g_income 7 -previewScreen receivedincome $N
still g_received 7 -previewScreen received $N
still g_loan 7 -previewScreen loan $N
still g_settleentry 6 -previewScreen settleentry $N
still g_transfer 6 -previewScreen transferentry $N
still g_billnew 6 -previewScreen billnew $N
still g_incomeedit 6 -previewScreen income $N
still g_addaccount 6 -previewScreen addaccount $N
still g_settle 6 -previewScreen settle $N
still g_incomingrepay 7 -previewScreen incomingrepay $N
bash preview/publish.sh
motion testRepayment
motion testNoticeRepayment
bash preview/publish.sh
motion testIncome
bash preview/publish.sh
units
bash preview/publish.sh
motion testFriendForms
motion testSettleOnPage
bash preview/publish.sh
