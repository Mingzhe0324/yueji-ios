# Bank notices, the review list, settling from a notice and backups.
look light
clock 13
N="-festivalThemes NO"
A="backup backupdetails protect inbox incoming incomingrepay notice noticeincome recorded allocate netsettle"
for s in $A; do still a_$s 5 -previewScreen $s $N; done
# A folder is chosen (a made-up bookmark) and the last copy went well, then one that failed.
B="-autoBackupBookmark <00> -autoBackupFolderName YueJi-Backups -autoBackupLastDate 1766500000"
still a_backup_on 5 -previewScreen protect $N $B
look dark
for s in inbox incoming noticeincome netsettle backup; do still b_$s 5 -previewScreen $s $N; done
look light
size accessibility-extra-large
for s in inbox incoming noticeincome netsettle backup recorded; do still c_$s 5 -previewScreen $s $N; done
size large
bash preview/publish.sh
units
