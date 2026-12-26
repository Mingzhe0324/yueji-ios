# The parking timer on the real Lock Screen and Dynamic Island, and the two widgets on the real Home Screen: signed, with the
# shared folder, so that they can read what the app writes.
signed
look light
clock 13
motion testParkingCard
stamp "signed timer over"
bash preview/publish.sh
motion testJarWidget
stamp "jar over"
bash preview/publish.sh
motion testWidget
stamp "moon widget over"
bash preview/publish.sh
