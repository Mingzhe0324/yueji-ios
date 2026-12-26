# The corrected star path test first, then every form test and the walkthrough of 2.5.0.
look light
clock 13
forms TransactionFormTests/testAMissingDayIsFilledInOnTheStarPath
stamp "star day filled over"
bash preview/publish.sh
rm -rf Forms.xcresult
again
forms
stamp "every form over"
bash preview/publish.sh
walk
stamp "walk finished"
bash preview/publish.sh
