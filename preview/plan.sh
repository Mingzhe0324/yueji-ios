# Where each question appears beside what raised it; the entry page's small title; the date row; the small actions once more.
signed
look light
clock 13
rm -f motion.log
motion testQuestions
stamp "questions asked"
bash preview/publish.sh
motion testSettledRows
stamp "title and date read"
bash preview/publish.sh
motion testSmallActions
stamp "small actions again"
bash preview/publish.sh
