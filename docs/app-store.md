# The App Store page

The texts for App Store Connect (LATE-87), written in December 2026. For the App Store page of the first version, 2 March 2027. A draft until it is approved. The plan with dates is in LATE-85.

It only says what the iPhone and Mac app on main does now. Read it again when the launch version is settled:

- **Naming people and animals** (LATE-112) is not mentioned. If it makes the launch version, add it here and check the line about privacy.
- **AI Balalaika** is not mentioned, because it is not developed yet.
- **The other phone platform** must not be mentioned. Apple's guideline 2.3.10 forbids it. The front page of the site does mention it, which is fine.

## The same in both languages

| Field | Value |
| --- | --- |
| Countries | All, for both iPhone and Mac |
| Main language | English (U.K.), with Danish as the second. Shoppers elsewhere see the main one |
| Category | Photo & Video |
| Support URL | https://latedeveloper.dk/ (https://latedeveloper.dk/da/ in Danish). The contact address is at the bottom |
| Marketing URL | The same |
| Privacy policy | https://latedeveloper.dk/privacy/ (https://latedeveloper.dk/da/privatliv/ in Danish) |
| Privacy answers | [store-privacy.md](store-privacy.md) |
| Copyright | 2027 Tommy Eriksen |
| Release | Manually, on 2 March |

iPhone and Mac have a page each, with the same texts.

## English (U.K.)

**Name** (14 of 30)

```
Late Developer
```

**Subtitle** (27 of 30)

```
Forgotten photos, developed
```

**Promotional text** (143 of 170)

```
You have thousands of photos you never look at. Dodge goes through them while your phone is charging, and develops the ones worth another look.
```

**Keywords** (100 of 100)

```
darkroom,camera roll,library,edit,enhance,straighten,crop,light,colour,memories,holiday,trip,private
```

**Description** (1522 of 4000)

```
Most of us have thousands of photos we never look at again. Late Developer goes and finds them.

While your iPhone is charging, or your Mac is on power, it goes through your library. It picks a photo or a small series worth another look and develops a copy. You compare before and after, and keep it or bin it. That’s all there is to do.

MEET DODGE
Dodge is a small film canister in an apron, and he does the work. He sorts out the light and the colours, puts a crooked horizon straight and crops when it helps. Then he tells you what he did, in plain words. He’s rarely excited about it.

WHAT HE FINDS
• Single photos you’d forgotten about.
• Trips and busy days, picked out and given one look, so they belong together.
• The sharper moment in a shaken Live Photo, if you let him look for it.

YOU DECIDE
• Your original is never changed. What you keep is saved as a copy next to it.
• Undo his crop if you liked it better before.
• Changed your mind about one you binned? You have 30 days.
• He learns from what you keep and what you bin.
• Choose how far he may go.

IN A HURRY?
Share a photo to the app, and it jumps the queue.

YOUR PHOTOS STAY YOURS
Everything is developed on your own device, and the app never uploads your photos. No account, no ads and no tracking. You can choose to send anonymous statistics about his edits. That’s off until you say yes.

ON THE MAC
Dodge sits in the menu bar and carries on when you close the window, as long as the Mac is on power.

Late Developer is in English and Danish.
```

## Danish

**Name** (14 of 30)

```
Late Developer
```

**Subtitle** (26 of 30)

```
Glemte billeder, fremkaldt
```

**Promotional text** (141 of 170)

```
Du har tusindvis af billeder, du aldrig kigger på. Dodge går dem igennem, mens telefonen lader, og fremkalder dem, der fortjener et kig mere.
```

**Keywords** (100 of 100)

```
mørkekammer,foto,kamerarulle,redigering,ret op,beskær,lys,farver,minder,ferie,tur,bibliotek,privat
```

**Description** (1620 of 4000)

```
De fleste af os har tusindvis af billeder, vi aldrig kigger på igen. Late Developer finder dem frem.

Mens din iPhone lader, eller din Mac er på strøm, går appen dit fotobibliotek igennem. Den finder et billede eller en lille serie, der fortjener et kig mere, og fremkalder en kopi. Du sammenligner før og efter, og så gemmer eller kasserer du. Mere er der ikke i det.

MØD DODGE
Dodge er en lille filmrulle i forklæde, og det er ham, der laver arbejdet. Han får styr på lyset og farverne, retter en skæv horisont op og beskærer, når det hjælper. Bagefter fortæller han ligeud, hvad han har gjort. Han er sjældent oppe at køre over det.

DET FINDER HAN
• Enkelte billeder, du havde glemt.
• Ture og travle dage, udvalgt og med samme udtryk, så de hører sammen.
• Det skarpere øjeblik i et rystet Live Photo, hvis han må lede efter det.

DU BESTEMMER
• Originalen bliver aldrig ændret. Det, du gemmer, bliver lagt som en kopi ved siden af.
• Fortryd hans beskæring, hvis du bedre kunne lide det hele.
• Har du kasseret et billede, har du 30 dage til at fortryde.
• Han lærer af, hvad du gemmer, og hvad du kasserer.
• Vælg selv, hvor langt han må gå.

HAR DU TRAVLT?
Del et billede til appen, så kommer det foran i køen.

DINE BILLEDER ER DINE
Alt bliver fremkaldt på din egen enhed, og appen lægger aldrig dine billeder på nettet. Ingen konto, ingen reklamer og ingen sporing. Du kan vælge at sende anonym statistik om hans rettelser. Den er slået fra, til du siger ja.

PÅ MAC
Dodge sidder i menulinjen og arbejder videre, når du lukker vinduet, så længe din Mac er på strøm.

Late Developer findes på dansk og engelsk.
```

## Notes for App Review

The app normally works in the background and takes its time, so the reviewer needs a quick way to see it. Test this on the launch version before it is sent, and correct the times if they are wrong.

```
Late Developer needs no account.

The quickest way to see it work: open any photo in the Photos app, tap Share and choose Late Developer. The app develops it at once. You can then compare before and after, and keep or bin it. On a Mac, open a photo file with Late Developer.

To see it find photos by itself: allow access to the photo library and keep the app open. It looks through the library first, and shows a find when it has seen enough. With a large library this can take several minutes.

After that it works in the background with BGProcessingTask while the iPhone is charging, and on a Mac from the menu bar while the Mac is on power.

All photo work is done on the device. The original is never changed. The app only sends anonymous counts of edits, and only if the user says yes when asked.
```

## Pictures

Six per language, for iPhone and Mac. See [the pictures](../design/screenshots/README.md). The final ones must be taken from the version that goes to the App Store.

From April 2027 Apple also asks for iPhone Duo pictures from apps built with the iOS 27.1 SDK or later, so the first update after launch may need them.

## Limits, checked 2026-12-28

[Description, keywords and promotional text](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/), [picture sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/), [review guidelines](https://developer.apple.com/app-store/review/guidelines/). Keywords are counted in bytes, so æ, ø and å count double. Words from the name and subtitle are not repeated in the keywords.
