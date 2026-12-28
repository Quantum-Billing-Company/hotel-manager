# Quantum Hotel: free offline hotel management

Hotel management software for hotels, furnished apartments and guest houses on Android and Windows. It runs fully offline: reservations, rooms, guests and the price list stay in a database on the phone, tablet or PC, and one Windows PC can serve the hotel's other devices on the local network.

**Website:** [docs/](docs/index.html), for https://quantum-billing-company.github.io/hotel-manager/ · [Privacy policy](docs/privacy.html)

**Languages:** English and العربية (right-to-left), for the screens and for every printout.

## Features

- **Front desk**
  - Arrivals, guests in house, departures, upcoming stays and history, with search by reservation number, room or guest.
  - Reservations by room type or room, adults and children, meals (room only, breakfast, half or full board), source (direct, walk-in, phone, website, Booking.com, Airbnb, Expedia, Agoda, Gathern, corporate) and the site's reference, arrival time and other guests.
  - Day use by the hour.
  - Deposits held on the guest's account and taken off the invoice at check-out.
  - Night audit: arrivals that did not come (no-show), guests past their departure, and stayover cleaning.
- **Room chart:** every room by day for 7, 14 or 30 days, stays coloured by status, free rooms left per type and per night, stays still without a room, and a tap on an empty night to book it.
- **Rates and discounts**
  - Night and weekend rates per room type (weekend nights set in Settings, Thursday and Friday by default), and an hourly day-use rate.
  - Seasons for all types or one type, with their own rates and a minimum stay.
  - Extra adult and child charges, a guest's corporate discount or a weekly or monthly long-stay discount (whichever is bigger), then a promo code (percent or amount, dates, minimum nights), or an agreed fixed rate.
  - The bill shows the room nights grouped by rate with their dates and season.
- **Check-in and check-out**
  - Guest ID type and number and nationality (can be required), a registration card with the hotel's terms and the guest's signature line.
  - Charges on the folio: restaurant, minibar, laundry, sessions and services. Move a guest to another room, with or without re-pricing.
  - Check-out makes one invoice with every charge, warns about money due and laundry not delivered, cancels the room's keys and sends the room to housekeeping.
  - WhatsApp messages for the confirmation, a welcome with the room and door code, and a thank-you, in the hotel's own words.
- **Key cards and door locks:** a key card or door code is issued at check-in for the stay's dates and cancelled at check-out. Systems: cards by hand (the card number is recorded), door codes made by the app, TTLock smart locks (door code, and card where the lock takes one), and a card encoder through a small bridge program. Key sleeves print with the room, dates, Wi-Fi and door code.
- **Housekeeping:** room status (clean, dirty, being cleaned, inspected, out of order), a cleaning task at every departure, stayover, turndown, inspection, deep clean and maintenance tasks by housekeeper, and out-of-order rooms taken out of availability.
- **Laundry:** guests' garments by piece for wash, dry clean or press, with express service at a surcharge, ready times, status from received to delivered, and the order on the guest's bill.
- **Restaurant, minibar and services:** a counter that sells to visitors or charges a guest's room, minibar stock, and services such as airport transfers and extra beds.
- **Sessions:** spa, gym, pool, meeting rooms, transfers and tours by time and staff member, with a clash check, a price, and a tap to charge it to the room.
- **Booking sites**
  - iCal: paste a room's calendar link from Booking.com, Airbnb, Gathern, Agoda, Expedia or any site. New bookings come in as reservations, changed dates move them, and cancelled ones are cancelled. Clashes with your own bookings are shown.
  - Each room's calendar can be given to the sites (`/ical/<token>.ics` on the shop server, or a public address set in Settings) so they close the nights you sell. The calendar shows taken nights only, no guest details.
  - Channex channel manager: sends rates and availability for a year and pulls new bookings, once a Channex account and API key are set.
- **Cashier shifts:** open with the opening cash, close with the counted cash, and see the shortage or overage.
- **Shop server for several devices:** turn it on on the Windows PC in Settings › Shop server; reception, housekeeping tablets and the restaurant connect by scanning its code.
- **Staff:** manager, reception, housekeeping, laundry, kitchen, waiter, maintenance, driver and therapist, with hours, salary and commission.
- **Saudi Arabia (ZATCA):** tax invoices with the QR code, and Phase 2 (Fatoora) signing and reporting with a credit note when a signed invoice is voided.
- **Reports** with PDF export: occupancy with ADR and RevPAR by source and room type, front office (bookings, cancellations, no-shows, average stay and lead time), revenue by department, housekeeping, laundry, sessions, staff, guests, sales, product profit, tax, expenses, purchases, receivables, payables and stock.
- **Purchases and expenses** with hotel expense categories, suppliers, and **backup and restore** of the whole database to a single file.
- **Sample data** on the first start, in Arabic or English: four room types with 18 rooms, a season, a promo code, a menu, a minibar, laundry prices and services.

## What needs an outside account

These parts are built and tested without one, but need the vendor's or site's account to work for real:

- **TTLock locks:** a TTLock Open Platform developer account (client id and secret) and the hotel's TTLock app account, entered in Settings › Door locks. Each room's lock id goes in the room's Lock ID.
- **Card encoders (Salto, dormakaba, VingCard, Onity and others):** a bridge program on the encoder PC that answers `POST /issue` and `POST /revoke` (JSON with the room, lock id, card number and valid dates) and `GET /ping`, built with the lock maker's SDK and licence. Until then, use cards by hand or door codes.
- **Channex:** a Channex account, its API key and property id, and each room type's Channex room type and rate plan ids.
- **Sites reading the app's room calendars:** the shop server must be reachable from the internet, or a public address set in Settings.
- **Shomoos / NTMP guest reporting (Saudi Arabia)** is not built: it needs an account with the authority.

## Windows

- **Install:** `quantum-hotel-setup.exe` installs for the current user, with no admin prompt.
- **Data:** the database is in `%APPDATA%\QuantumHotel`, never in the program folder. Upgrades keep it, and uninstalling asks before it deletes it.
- **Updates:** the app checks the latest GitHub release and offers the new version.
- **Shop server:** listens on port 8787 (changeable) and answers discovery on UDP 8788. Windows may ask to allow it through the firewall the first time.
- `QUANTUM_HOTEL_DB` set to a file path makes the app use that database file instead.

## License

[PolyForm Shield 1.0.0](LICENSE), Copyright (c) 2026 Quantum Billing, LLC.

Bundled fonts are under the SIL Open Font License: [Cairo](assets/fonts/Cairo-OFL.txt) for body text and [Lalezar](assets/fonts/Lalezar-OFL.txt) for Arabic headings.

You can use the app for free, including to run a hotel or business. You may not sell it, or use its code to provide a product that competes with it.

Need branches, accounting or more users? See [Quantum Billing](https://www.quantum-billing.com/en), from the same team.

## Building

No local Flutter install is needed. The GitHub Actions workflows handle it:

- [`.github/workflows/android.yml`](.github/workflows/android.yml) runs `flutter create`, builds the APK and AAB and uploads them as artifacts. A `v*` tag publishes to Google Play when the Play key is set.
- [`.github/workflows/windows.yml`](.github/workflows/windows.yml) builds the Windows app, the zip and the Inno Setup installer ([`installer/quantum-hotel.iss`](installer/quantum-hotel.iss)), then checks that an upgrade and an uninstall keep the data.
- [`.github/workflows/zatca.yml`](.github/workflows/zatca.yml) runs the tests, including a live onboarding and reporting with ZATCA's developer portal.
- [`.github/workflows/screenshots.yml`](.github/workflows/screenshots.yml) takes the store and website screenshots on an Android emulator, in English and Arabic. It runs by hand, or on a push to a `claude/` branch whose commit message has `[shots]` in it.

To build locally instead (use `--platforms windows` for Windows):

```sh
flutter create --org com.quantumbilling --project-name hotel_manager --platforms android .
flutter pub get
flutter run
```
