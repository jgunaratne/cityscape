# Zoneborough 1.0 release steps

Store text, screenshots and web pages are in [store](store).

## Before anything else

- [ ] **Ownership.** Confirm you have the right to publish and sell the app, with any written approval you need.
- [ ] **Asset rights.** Confirm you may sell the generated music, icon, textures and sound effects.

## Build

1. Use Xcode 26 or later with the iOS 26 SDK or later. App Store Connect rejects older ones.
2. Run `./scripts/check-zoneborough.sh`. It checks saves, game rules and layouts, then builds the player and developer versions for the simulator. It doesn't sign or upload anything.
3. The project signs automatically with team `HM32H656B6`, the same as PodPal.
4. Raise the build number for every upload, in the target's General tab and in `project.yml`.

## Test on devices

- [ ] Install fresh in airplane mode. Try the tour, Jump in and Start from scratch.
- [ ] Check iPhone Duo closed and open, a regular iPhone, and iPad full screen and in a narrow window. Turn each one sideways.
- [ ] Repeat with the largest text size, VoiceOver and Reduce Motion. Nothing should be cut off or overlap.
- [ ] Build, tap and undo a road and a zone. Add power and water. Reach a milestone, quit, and reopen.
- [ ] Share a photo and choose Save Image.
- [ ] Export, import and restore a city. Cancel each one once. Try a damaged file.
- [ ] Play 15 minutes in a large city. Watch for heat, slow frames and memory growth.

## Submit

1. The privacy policy is live at https://gunaratne.com/zoneborough/privacy. After approval, add the App Store link and badge to the game’s listing on the home page.
2. In App Store Connect, create the app: iOS, name from `store/listing.md`, bundle ID `com.gunaratne.zoneborough`, SKU `zoneborough`. If the bundle ID isn't listed, run `./scripts/archive.sh` first, which registers it.
3. In Terminal on the Mac, not over SSH, run `./scripts/archive.sh --upload`. Or run it without `--upload` and use Validate App and Distribute App in Xcode's Organizer. If Xcode offers to revoke a certificate, stop and check the login keychain first.
4. Fill in the listing from `store/listing.md` and add the screenshots. Answer the age rating and App Privacy questions, and set a price.
5. For sales in the EU, declare your trader status.
6. Test the uploaded build in TestFlight on iPhone and iPad.
7. Choose Manually release this version, then submit for review.
