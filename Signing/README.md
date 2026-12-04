# Signing entitlements

CI builds an unsigned IPA. Before packaging, it ad-hoc signs the app and the widget extension with these entitlements so that
AltStore or SideStore sees the App Group and registers it for your Apple ID. The App Group lets the budget widget read the
totals the app writes. AltStore renames the group with your team ID and updates `ALTAppGroups` in both Info.plists; the app
and the widget read the name from there.
