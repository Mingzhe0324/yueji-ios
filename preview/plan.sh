# 2.1.0: the moon beside the amount that is typed: every form as it opens, then in someone's hand.
look light
clock 13
N="-festivalThemes NO -previewStill YES"
still m_editor 14 -previewScreen editor $N
still m_income 6 -previewScreen income $N
still m_transfer 6 -previewScreen transferentry $N
still m_loan 6 -previewScreen loan $N
bash preview/publish.sh
motion testCompany
bash preview/publish.sh
still m_bill 6 -previewScreen billform $N
still m_account 6 -previewScreen addaccount $N
still m_goal 6 -previewScreen goalnew $N
still m_settle 6 -previewScreen settleamy $N
still m_repay 6 -previewScreen repay $N
still m_edit 6 -previewScreen split $N
bash preview/publish.sh
look dark
still m_editor_dark 6 -previewScreen editor $N
still m_income_dark 6 -previewScreen income $N
bash preview/publish.sh
