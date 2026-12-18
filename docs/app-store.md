# App Store release

Everything App Store Connect asks for, ready to paste. The store copy is Turkish, the primary language. The app ships for iPhone only.

## Before submitting

1. Apply [0021_overall_match_rating.sql](../supabase/migrations/0021_overall_match_rating.sql) and [0022_remove_group_member.sql](../supabase/migrations/0022_remove_group_member.sql) to the hosted project, in order and once. The 1.0 client needs both.
2. Deploy `main` to Vercel. Then open [abonman.vercel.app/gizlilik](https://abonman.vercel.app/gizlilik), [/kullanim-sartlari](https://abonman.vercel.app/kullanim-sartlari) and [/destek](https://abonman.vercel.app/destek).
3. Create the review account (see [App Review](#app-review)).
4. Build and upload `1.0.0+4` as described in the README, then pick that build on the version page.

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
| User-generated content | Yes. Display names and profile photos are visible inside invite-only groups. Players can report a player from the player card; admins can remove players. |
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

**Notes for the reviewer**

```text
Abonman organizes weekly amateur football (halı saha) games for private, invite-only groups. The demo account below is already a member of a demo group with upcoming and completed matches.

- Matches tab: join or leave the squad, see the waitlist and the pitch.
- After a completed match, open the match and its "Skor ve oy" tab to rate players and pick the MVP.
- Report a player: open any player's card and tap the flag icon.
- Remove a player (admins): Profil → Yönetim paneli → Üyeler ve misafirler → player → Gruptan çıkar.
- Delete account: Profil → Hesabımı sil (bottom of the screen), confirmed with the password.

The app uses only standard HTTPS encryption. There are no in-app purchases, ads or tracking.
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
