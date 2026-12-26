# What the everyday sky costs while nothing happens, compiled like the app people install.
optimised
look light
clock 13
for t in testIdleNoSky testIdleKites testIdleBalloons testIdleSeeds testIdleNewYear testIdleStill; do profile $t 8; done
stamp "costs over"
bash preview/publish.sh
