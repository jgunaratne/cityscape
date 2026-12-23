# Zoneborough 1.0 release steps

This is a finished build for personal devices. There are no plans to submit it to the App Store now. To install it, follow Build and Test on devices. Keep the rest for later.

Store text and web pages are in [store](store).

## Before anything else

- [ ] **Ownership.** Confirm you have the right to publish and sell the app, with any written approval you need.
- [ ] **Asset rights.** Confirm you may sell the generated music, icon, textures and sound effects.

## Build

1. Use Xcode 26 or later with the iOS 26 SDK or later. App Store Connect rejects older ones.
2. Run `./scripts/check-zoneborough.sh`. It checks saves, game rules and layouts, then builds the player and developer versions for the simulator. It doesn't sign or upload anything.
3. In Xcode, select the Zoneborough target, then Signing & Capabilities, and choose your team. Copying the project again resets this.
4. Raise the build number for every upload.
5. Check that Release has neither `DEBUG` nor `ZONEBOROUGH_DEV` set.

## Test on devices

- [ ] Install fresh in airplane mode. Try the tour, Jump in and Start from scratch.
- [ ] Check iPhone Duo closed and open, a regular iPhone, and iPad full screen and in a narrow window. Turn each one sideways.
- [ ] Repeat with the largest text size, VoiceOver and Reduce Motion. Nothing should be cut off or overlap.
- [ ] Build, tap and undo a road and a zone. Add power and water. Reach a milestone, quit, and reopen.
- [ ] Share a photo and choose Save Image.
- [ ] Export, import and restore a city. Cancel each one once. Try a damaged file.
- [ ] Play 15 minutes in a large city. Watch for heat, slow frames and memory growth.

## Submit

1. In App Store Connect, create the app with bundle ID `com.gunaratne.zoneborough`.
2. Replace the date and email in `store/privacy.html` and `store/support.html`. Host both and add their URLs.
3. Fill in the listing from `store/listing.md`. Answer the age rating and App Privacy questions, and set a price.
4. For sales in the EU, declare your trader status.
5. In Xcode, choose Product, then Archive, then Validate App. Fix anything it reports, then distribute.
6. Test the uploaded build in TestFlight on iPhone and iPad.
7. Add screenshots from that build and submit for review.
