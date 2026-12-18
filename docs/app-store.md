# App Store release

Everything App Store Connect asks for, ready to paste. The store copy is Turkish, the primary language. The app ships for iPhone only.

## Before submitting

1. Database: migrations 0021, 0022 and 0023 have been live since 18 December 2026. Do not replay 0021, it would overwrite newer overall scores.
2. Deploy `main` to Vercel. Then open [abonman.vercel.app/gizlilik](https://abonman.vercel.app/gizlilik), [/kullanim-sartlari](https://abonman.vercel.app/kullanim-sartlari) and [/destek](https://abonman.vercel.app/destek).
3. Create the review account (see [App Review](#app-review)).
4. Build and upload `1.0.0+5` as described in the README, then pick that build on the version page.

## App information

| Field | Value |
|---|---|
| Name | Abonman |
| Subtitle | Halı saha kadro ve maç takibi |
| Primary language | Turkish |
| Bundle ID | app.abonman.mobile |
| Primary category | Sports |
| Secondary category | Social Networking |
| Content rights | Does not contain third-party content |
| Copyright | 2026 Arjin Renas Akgül |
| Price | Free, no in-app purchases |

## URLs

| Field | URL |
|---|---|
| Privacy Policy URL | https://abonman.vercel.app/gizlilik |
| Support URL | https://abonman.vercel.app/destek |
| Marketing URL | https://abonman.vercel.app |

The three pages are generated from `lib/people/policy_text.dart`, the same text the app shows. After editing that file run `dart run tool/legal_pages.dart`; `test/legal_pages_test.dart` fails until the pages match.

## Version 1.0

**Promotional text** (170 characters max, editable without review)

```text
Haftalık halı saha maçını tek yerden yönet: kadroya yazıl, yedek sırasını takip et, maçtan sonra oyuncuları puanla ve maçın oyuncusunu seç.
```

**Description**

```text
Abonman, her hafta aynı ekiple halı saha maçı yapan gruplar için. WhatsApp'ta liste tutmaya, "kim geliyor?" diye sormaya ve takımları elle kurmaya son.

KADROYA YAZIL
• Maç açıldığında tek dokunuşla asil kadroya ya da yedek sırasına yazıl.
• Biri çekildiğinde sıradaki yedek otomatik olarak kadroya girer.
• Kaleci kontenjanı, kayıt saati ve geç iptal kuralları grubuna göre ayarlanır.
• Maçı takvimine ekle, sahanın konumunu ve hava durumunu gör.

DENGELİ TAKIMLAR
• Takımları oyuncuların puanına, formuna ve mevkisine göre dengeli kur.
• Taktik tahtasında dizilişi göster, takımları grupla paylaş.

MAÇTAN SONRA
• Goller ve asistler tek ekranda girilir.
• Her oyuncuya 1–10 arası genel puan ver, istersen beş özelliği ayrıca puanla.
• Maçın oyuncusunu seç. Oylar gizlidir, sonuçlar herkes oyladıktan sonra açılır.

İSTATİSTİK VE OYUNCU KARTLARI
• Sezon ve tüm zamanlar sıralaması, gol, asist, MVP ve katılım tabloları.
• Son maçlara göre form, ikili karşılaştırmalar ve en iyi ortaklıklar.
• Her oyuncunun paylaşılabilir oyuncu kartı.

GRUBUNA ÖZEL
• Gruplar davetle çalışır; davet kodu veya bağlantısıyla katılırsın.
• Birden fazla grupta oynayabilir, aralarında tek dokunuşla geçebilirsin.
• Yöneticiler sahaları, sezonları, misafir oyuncuları ve grup ayarlarını yönetir.

Abonman reklam göstermez ve kişisel verilerini satmaz.
```

**Keywords** (100 characters max, comma separated, no spaces after commas)

```text
halı saha,futbol,maç,kadro,takım,yedek,oyuncu puanı,mvp,istatistik,abone,sahaya,lig,arkadaş,kaleci
```

**What's New**: leave empty for the first release.

## Age rating

Answer the questionnaire as follows. Apple calculates the rating.

| Question | Answer |
|---|---|
| Violence, sexual content, profanity, horror, drugs, alcohol, medical content | None |
| Gambling (real money) | No |
| Simulated gambling | None. The prediction league awards points only; the terms forbid betting. |
| Contests | None |
| User-generated content | Yes. Display names and profile photos are visible inside invite-only groups. Players can report or block a player from the player card; admins can remove players. |
| Messaging and chat | No |
| Unrestricted web access | No |
| Advertising | No |
| Parental controls, age assurance | No |

## App privacy (nutrition label)

Tracking: **No**, the app does not track. No advertising or analytics SDKs.

| Data type | Collected | Linked to user | Purpose |
|---|---|---|---|
| Contact Info → Name | Yes | Yes | App Functionality |
| Contact Info → Email Address | Yes (optional, for email accounts) | Yes | App Functionality |
| User Content → Photos or Videos | Yes (optional profile photo) | Yes | App Functionality |
| User Content → Other User Content | Yes (positions, shirt number, match registrations, goals, assists, ratings) | Yes | App Functionality |
| Identifiers → User ID | Yes | Yes | App Functionality |

Not collected: location (weather uses the pitch's saved coordinates), contacts, health, financial info, browsing or search history, usage data, diagnostics, purchases.

## App Review

**Sign-in required**: yes. Create a review account before submitting:

1. Sign up in the app with a username and password.
2. Join a group that has upcoming and completed matches. A demo group with a few guest players works.
3. Enter the credentials under *Sign-In Information*.

**Notes for the reviewer** (4,000 characters max)

Apple asked for these seven answers on the first submission (guideline 2.1, new app). Send the same text as the reply, with a screen recording made on a physical iPhone.

```text
1. SCREEN RECORDING
Attached. Recorded on an iPhone 16e with the submitted build. It starts with launching the app and shows registration, login, joining a group, the main match flow, reporting and blocking a player, removing a player, leaving a group and deleting an account. The app has no paid content.

2. PURPOSE AND AUDIENCE
Abonman is for groups of friends in Turkey who play amateur football (halı saha) every week. Organizers usually manage the player list, substitutes and teams by hand in chat apps. Abonman gives the group one place for match sign-up, an automatic waitlist, balanced teams, scores, player ratings and statistics. Anyone can create an account and start a group. Groups are invite-only.

3. ACCESS
The app is in Turkish. Demo account (group admin):
Username: [USERNAME]
Password: [PASSWORD]
- Maçlar tab: open a match, tap "Kadroya katıl" to join the squad.
- Completed match > "Skor ve oy": rate players and choose the player of the match.
- Kadro and İstatistik tabs: player cards and statistics.
- Join a group: Gruplarım > "Gruba katıl", with an invite code.
- Delete account: Profil > "Hesabımı sil", confirmed with the password.

User-generated content is limited to names, profile photos and short labels such as group, venue, match and poll titles. There is no chat, public feed or contact between strangers.
- Report: open another player's card > menu (top right) > "Oyuncuyu bildir". We review reports within 24 hours.
- Block: same menu > "Oyuncuyu engelle". The player's name and photo are hidden everywhere in the app for the blocker. Blocks are managed in Profil > "Engellenen oyuncular".
- Remove: Profil > "Yönetim paneli" > "Üyeler ve misafirler" > player > "Gruptan çıkar". The removed player loses access to the group.
- Leave: any member except the owner can leave through Profil > "Gruptan ayrıl".

4. EXTERNAL SERVICES
- Supabase: authentication, database, file storage, server functions
- Vercel: hosting for the web version, invite links and policy pages
- Open-Meteo: weather forecast for the venue's location
- Google Maps: opened externally for venue directions
No payment processors, AI services, advertising or analytics.

5. REGIONS
The app works the same way in all regions. The interface is in Turkish and match times use Turkey time.

6. REGULATED INDUSTRY OR PROTECTED MATERIAL
Not applicable. Score predictions earn points only, with no money or prizes. The pitch fee screen is a checklist for splitting the cost of a real-world pitch rental. The app does not process payments.

7. IN-APP PURCHASE
None. The app is free.
```

**Contact information**: the account holder's name, phone and the support email from `lib/people/policy_text.dart`.

## Screenshots

App Store Connect needs one iPhone set at 6.9 inches (1320 × 2868), which it scales down for smaller phones. Generate them with sample data:

```sh
flutter test test/app_test.dart test/people_flow_test.dart test/game_test.dart --dart-define=CAPTURE=true --dart-define=STORE=true
```

The widget tests render each screen at 440 × 956 points and 3× scale, and write the files to `build/store/`, numbered in upload order: match list, player card, rating a player, MVP pick, results podium. `storeScreens` in `test/screenshots.dart` picks and orders them.

## Export compliance

`ITSAppUsesNonExemptEncryption` is false in `Info.plist`, so App Store Connect skips the encryption question.
