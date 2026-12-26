# Changelog

## 1.2.1

Mostly the subtitle reading, plus one grain fix that matters for every grainy film. The release
candidates below [rc1 to rc19] have every detail; in short:

- **Two more readers for the subtitles in doubt, both optional**: Tesseract [the best models, nine
  languages] and a heavier AI, Qwen3-VL 8B or 4B by graphics memory. Where the readers agree, the word is
  fixed; the AI check refuses what the ink, the dictionary or the other readers do not support [in every
  language: no made-up words, no digits inside words].
- **Romanian, much closer to English quality**: accents checked from the letter shapes in the picture,
  ș/ț and î/â, the hyphenated forms [ți-a, s-o, n-am, l-am], quotes, and a word base built from ordinary
  SRT files that puts back missing accents. All Romanian rules are kept apart from English.
- **English and SDH**: speaker names [ROY:, WOMAN ON PA:] stay as written and start a sentence, I've / I'm
  keep their capital, abbreviations [STD, R.I.P.D.] stay, and the words people say [gotta, whoo, 'em] are
  left alone. The [?] marks dropped from 237 to 12 on a full SDH film.
- **OCR history and learned fixes**: tracks kept with a reference SRT teach fixes for the next films;
  stored in ocr_learn, a folder for each language, never touched by updates.
- **Subtitles page**: the OCR settings, the readers and an OCR log that shows each step live sit in the
  APP DEFAULTS card; the track list shows about 12 tracks and keeps its width with long file names.
- **Grain plan fix**: when the texture check decided part of a heavy grain was texture, that part was
  added to the floor every scene subtracts, and most scenes of a grainy film came out with no grain: no
  denoise, almost no grain put back and a file up to twice as big. Scenes now subtract the strength
  ladder's own floor, and the texture check may take off less on heavy grain [Home Alone 2: 80% of the
  film at level 0 became levels 2-4]. Films where the check agreed are planned as before.

## 1.2.1-rc19

Grain plan [Home Alone 2: 80% of the film got no denoise and ISO 25, about 7 Mb/s]:

- **Scene grain no longer measured against a raised floor.** When the texture check decides part of the grain
  is texture, that part went into the picture floor each scene subtracts. In a heavy-grain film the floor
  rose to the noise of a typical scene [3.32 against a median of 3.30], so most scenes came out with no grain:
  no denoise, almost no grain put back, a very big file. Each scene now subtracts the strength ladder's own
  floor and its grain is scaled by the texture check [the median scene there: 2.4 instead of 0]. Films where
  the check agreed are planned exactly as before.
- **Texture check limit follows the grain**: down to x0.5 up to a ladder grain of 1.5 [clean digital films,
  Tears of Steel], x0.75 from 2.5. AVC Blu-rays carry part of the grain from frame to frame, so frame
  differences see less of it [Home Alone 2: 1.48 against 3.75].
- Grain measurements are taken again once per film [cal9].
- A note in the log when more than half the segments measure no grain in a film that has grain.
- The grain table with the film's shape that SVT-AV1 turns down in the reference test is kept in the plan
  folder as grain_ref_rejected.tbl [the measure from the plain table is used, scaled the same way].

## 1.2.1-rc18

- **Subtitles page**: the track list card keeps its width; a long name [an external file] scrolls sideways in
  the list instead of widening the card and pushing the APP DEFAULTS card down.
- **Words people say** [English and the others, not Romanian] are left as read: "Spread 'em", "tell 'em" no
  longer become "'cm"; at the start of a sentence they get a capital ["whoo!" -> "Whoo!", "ROY: whoo-hoo!" ->
  "ROY: Whoo-hoo!"].
- **Abbreviations** like STD, DUI, ETA, IRS, CPR stay in capitals ["an STD" no longer becomes "an Std"].
- **Letters with dots** [R.I.P.D., U.S.A.] no longer end a sentence: "R.I.P.D. is not" keeps its small "is".

## 1.2.1-rc17

English test [R.I.P.D., 1389 lines]: Tesseract and the readers' votes fixed about 45 lines [live -> I've, 11m ->
I'm, Hels -> He's, Letts -> Let's, Howls -> How's, L 00k -> Look, Carse -> Carson...]. The slips:

- **AI check, every language**: an AI word with a digit among its letters that ours does not have is refused
  ["DEADO" -> "DEAD0"]; outside Romanian [it has its own check] an AI word that is not a real word, a name or a
  word people say is refused too ["(FLUSHING)" -> "(FUSHING)"; the dictionary passes any word in capitals, so it
  is checked in small letters].
- **Readers agree** keeps the capital I of "I've", "I'm", "I'll" [it took the small letter of our "live"].
- **Speaker names** [SDH: "NICK:", "WOMAN ON PA:", "OFFICER 2:"] stay as written ["WOMAN ON PA:" no longer
  becomes "WOMAN On Pa:", "ROY:" no longer "Roy:"], and the text after one starts a sentence ["OFFICER: Come
  on", "MALE REPORTER: We are" keep their capital].
- **Fewer [?] marks**: words inside a speaker's name or a [sound]/(sound), and words people say [gotta, gonna,
  wanna, kinda, whoo, hmm...] no longer make a line unsure. Fewer lines are read again by Tesseract and the
  heavier AI too.

## 1.2.1-rc16

R.I.P.D. on rc15: the Ia verbs, Încercam, te lăsam and Ioc -> loc all came out right; 38 lines marked unsure.
The small ones left:

- A two-word sign in capitals keeps its capitals ["ACUM 3-4 ZILE..." no longer becomes "Acum"].
- Romanian: a quote opened with ' and closed with " is a double quote ["'Aurul pe care l-au adus / ... Walker""
  -> "Aurul ... Walker"", "'Adolescentul e armean, / ... Hashanah.""].
- Romanian: no space before the hyphen of a short pronoun ["de a -ți petrece" -> "de a-ți petrece"].
- Romanian: a small î read as the capital at the start of a word inside a sentence becomes small again ["se
  Îmbrăcau", "Alte Întrebări?", "privește și Învață!", "Te Îndoiești", "tale Înțelepte", "Și mie Îmi e"]; a title
  whose next word has a capital too stays ["Odihniți-vă În Pace"].
- Romanian: "în viata" followed by de, lui, mea, ta, asta... is "în viața" [the life of: "în viața de
  dincolo"]; "în viață" alone [alive] stays.

## 1.2.1-rc15

- **Subtitles page: no more scrolling**: the left card keeps the track list, On by default and Image subtitles;
  the OCR buttons and switches moved into the APP DEFAULTS card on the right, under the three reader switches
  [AI OCR, Tesseract, heavier AI] and Setup and updates. Under the reader switches one line says which readers
  are used, turned off or not downloaded.
- **OCR log at the bottom of that card**: Test OCR and Read to SRT now show what the OCR is doing, step by step and
  with the time: copying the subtitles out, Windows OCR [subtitle 120 of 1163, with the accents from the
  picture, word base, learned fixes when on], the AI OCR [how many read], the subtitles in doubt, Tesseract,
  the heavier AI [loading the model, 6 of 70 read], fixing the text, and the result. It stays after the run.
- The subtitle track list shows about 12 tracks, then scrolls [was about 16].
- Test OCR waits up to 15 minutes when the heavier AI is on [it loads a model of several GB first], and stopping
  it also stops the AI server.

## 1.2.1-rc14

R.I.P.D. with Tesseract: "readers agree" cleaned 50 lines; this fixes its one slip.

- **"Ia" stays the verb**: Windows OCR, Tesseract and the AI all mix up I and l at the start of a word, so two
  readers agreeing on "la" proved nothing. Between "Ia" and "la" [both real words] the readers no longer
  decide; the Ia rules do, as before ["Ia-o cu ușurelul", "Ia-ți", "Ia-l!", "Ia loc!", "Ia te uită!" stay; "/ Ia
  muncă" still becomes "la"]. A word that is real only with the l still changes, in small letters inside a
  sentence ["Ioc" -> "loc", not "Loc"].
- **Word base**: "-am" never becomes "-ăm" [two tenses of the verb: "Încercam" and "te lăsam" stay].

## 1.2.1-rc13

Better reading of the picture itself, and two more readers for the subtitles in doubt. Everything new is
off or does nothing until it is switched on or downloaded, and changes a word only on clear evidence, so
English reads as before unless Tesseract or the heavier AI is there.

- **Accents from the picture** [Romanian, subtitles page: **Accents from the picture**, on by default]: each
  word's letters are matched with their own pieces of ink. A comma under t or s, a breve or circumflex over a,
  a circumflex over i that Windows OCR left out is put in [fata -> fața when the comma is there, viata ->
  viață, in -> în]. Accents are only put in, never taken out, and only when that makes a real word. Words
  whose letters touch, and slanted rows, are left as read. The log says how many words got their accents.
- **Tesseract** [Setup and updates > Tesseract, optional, about 150 MB]: the official Windows build and the
  best models for English, Romanian, French, German, Spanish, Italian, Portuguese, Polish and Russian. It reads
  the subtitles in doubt again [our read unsure or empty, or the AI read other words], on the CPU, a few at a
  time.
  - A word changes where two readers [the AI, Tesseract, the heavier AI] say the same other word, or where
    ours is junk and one reader has a real word one or two letters off. Never a single letter, never one of
    our accents lost, never our s-a, l-am. The steps column shows "readers agree".
  - The AI's whole line is taken when Tesseract read exactly the same line [and no accent of ours is lost].
- **Heavier AI** [Setup and updates > Heavier AI, optional]: Qwen3-VL [Apache 2.0], 8B on a graphics card
  with 9 GB or more, 4B from 5 GB. After the main read it takes the graphics card and reads only the
  subtitles in doubt, told the language; its read replaces GLM-OCR's for those lines and goes through the
  same check, with GLM-OCR's read as one more voice. GLM-OCR comes back for the next track.
- Both are used when downloaded, unless turned off in Setup or App settings [like the AI OCR]. The tess folder
  is never shipped and updates leave it alone.

## 1.2.1-rc12

R.I.P.D. again, with rc11 and the word base on.

- **Word base: only puts accents back, never changes what was right**
  - It only adds accents: an accent the OCR read stays ["Nu-mi păsa" no longer becomes "pasă"; "o viată"
    becomes "o viață", not "o viața"].
  - A different ending [clipa / clipă, ca / că, siguranța / siguranță: mostly the article] only when the next
    word itself asks for it: "clipa asta", "E clipa în care", "cu siguranța armelor", "Pentru ca Julia să" stay.
  - Never after "ar", "aș", "a" [the verb's own form: "ar exista"].
  - "să" always has a word after it: "înțelepciunea sa," stays.
  - Neighbours only across spaces and hyphens: a comma or a quote in between parts them.
  - A word real text never writes keeps its ending when another form is taken [politie -> poliție still].
- **Signs and titles**: a line mostly in capitals keeps its capitals ["RIPD copoi DE STRIGOI", "TREBUIE SĂ SE
  SPELE"]; a capitalised run the film writes in two subtitles or more is a title and keeps its capitals
  ["Odihniți-vă În Pace"]. A one-off title-case read is still put right ["Să-ți Ofere"].
- **"în" stays apart** from the word after it ["în viata" no longer becomes "înviata", a form of înviat].
- **Calls left as read**: dii, hăis, cea, ho, bre, aoleu... ["Dii," no longer becomes "Du,"].
- **A quote with a foreign word** is left as read ["Better man" no longer becomes "mân"].
- **The ! read as l** now also after calls the dictionary knows with the l ["Dal", "Ba dal" -> "Da!"] and after a
  capitalised word the film writes elsewhere ["Nickyl." -> "Nicky!"].

## 1.2.1-rc11

Romanian OCR, from a second film [R.I.P.D.]: the AI read helped on about 17 lines, made 8 wrong and had about 15
right reads thrown away. This closes most of that.

- **The AI may no longer break what was right**
  - A single small letter joined by a hyphen [s-a, l-am, Ce-i, nu-l], and a lone "i" before one [Tu i l-ai dat],
    is a real word: the AI's "să-a", "I-am", "îl l-ai" are not taken.
  - A word the AI adds next to the one it copies, which it also kept, is the same ink read twice: refused
    ["că să sunt"].
  - Where all our words are junk and none is near the AI's, the AI's words take their place instead of going in
    next to them ["v rernea" -> "vremea", "CLI tine" -> "cu tine"].
  - Our capital I read by the AI as l inside a sentence becomes the small l ["mă lași", not "mă Lași"].
  - Our comma at the end of a line stays when the AI drops it.
- **The word base settles the AI's real-word changes**: when real text writes the AI's word often and ours
  [almost] never, the AI's is taken ["Haldei" -> "Haide", "Stal" -> "Stai", "sugeii" -> "sugeți"]; otherwise
  ours stays as before ["bunicel", "polițiștii"]. A word real text writes often also counts as a word [names].
  Only with **Use the word base** on and a word base built.
- **"al" is a word** [Al doilea, al meu]: the AI's "Al" is no longer refused as junk.
- **New default fixes** [no AI needed]:
  - an ! read as l at the end of a word, at the end of a line or before a new sentence: "Dal" -> "Da!", "Nickl
    Prinde-l!" -> "Nick! Prinde-l!" [only when the word without the l is a word, and not when the film itself
    writes the word with the l: "Raul"]
  - an i read as î inside a word: "știi" from "ștîî", "Nimeni!" from "Nîmenîl."
  - rn read for m, a lone letter in front joined back: "v rernea" -> "vremea"
  - "în" stuck to the next word: "înviata" -> "în viața"
  - a capital I joined by a hyphen inside a sentence is the l: "Nu I-am" -> "Nu l-am"
  - "a doilea, a treilea..." -> "al doilea, al treilea..." ["a doua" stays]

## 1.2.1-rc10

- **Word base** [subtitles page, **Word base...**]: built from ordinary SRT files of any films, a language
  each [ocr_learn\<language>, never touched by updates]. Pick SRT files or a folder [and the folders below];
  the language comes from the file name or the text. Only the counts are kept: how often each word and each
  two words are written.
  - The OCR uses it [**Use the word base**] to put back accents: a word is only changed into another form of
    itself with other accents, when the words around it clearly ask for that form in real text [de față, cu
    tine, îi ține, în casă], or when its own form never turns up in real text and one other form clearly leads
    [politie -> poliție]. Every language with a word base; Romanian is the one it is made for.
  - Romanian files with too few accents [under 8% of the words; real text has about 20%] are left out, s and t
    with a cedilla become ș and ț, a file is never counted twice, and files that look like an OCR rip are
    flagged. The report lists what went in and what was left out.
  - Learned OCR fixes: a word written so in real text is a real word and is never fixed; a right form written
    in real text counts as read right.
  - The OCR history shows the word base of each language.
- **Subtitles page tidied**: the track buttons in one row, the two choices lined up, and an OCR section of its
  own [Test, Read to SRT now, OCR history, Word base; the three OCR switches under them].
- Profile setting ocr_words: on in RAZ Triangle, off in the stock profiles.

## 1.2.1-rc9

From the rc8 Kingsman run [65 lines better, 2 worse]:

- Romanian, the AI's "real word changed" check let two good fixes go: an I read as l at the start
  [nu-l Iasă -> lasă] and a word cut short with an apostrophe [dracul -> dracu'] are taken again.
- Romanian: "=" at the start of a line is the dialogue dash [=Juri? -> - Juri?]; the AI's full-width ! and ?
  are plain ones [La naiba！ -> La naiba!].
- **OCR history**:
  - the percentages use a point everywhere [14,0% was 14.0%];
  - quotes written as two apostrophes [''Bond''] are no longer read as part of the word;
  - a mistake whose right word we never read right anywhere is marked **[the reference?]**: most likely a
    misread in the reference SRT itself [lartă, SlM, lntră]. Those are never learned [rc7].

## 1.2.1-rc8

Romanian, from the Kingsman comparison with a reference SRT. Romanian tracks only.

- **Comma-accents the dictionary does not ask for**: the Windows dictionary also accepts words written without
  ț and ș, so they stayed. Now:
  - words never Romanian without the accent: poliție, puțin(i), țicnit, colț(uri), foițe, finețuri,
    frățioare, influența, mulțumesc... and the endings -ție, -ția, -ției, -țiune, -ții [situație, atenție; not
    martie, chestie];
  - words real both ways, by the words around them: față de mine, în fața ta, din fața, în față, cei de față;
    îi ține, puteți ține, ține cont, Ține.; de inteligență, la distanță, Ce coincidență!, O altă coincidență;
    viața, and viață after o, în, de, fără.
- **A lone l or I at the end of a line is the !** [Drace!, Calc-o!, Rufus!, noua eră!]; a king's or a part's
  numeral stays [Carol I, Partea I]. A lone Q is the ? [Arthur?], and Bravo 1. is Bravo!.
- **ți**: Ti—e -> Ți-e, ia-ti / să-ti -> ia-ți / să-ți; a dash between letters there is a hyphen.
- **A space after a comma between words** [Hai,țărâne -> Hai, țărâne].
- **The AI check**:
  - an AI read that says a word twice where ours does not is refused [mereu să să sărut];
  - one of our real words of 4 letters or more turned into another real word [not only accents] is refused,
    unless our other read agrees [tradiției -> tradiție, cartelele -> cartele, orizontală -> orientală,
    magazin -> magazine];
  - "accents lost" counts only Romanian's own accents [ă â î ș ț], so the AI may fix letters Romanian does
    not use [Galanąg -> Galahad, McDonalďs -> McDonald's].

## 1.2.1-rc7

- **Learned OCR fixes**: the right form of a fix must be a word our reads got right somewhere in the kept
  tracks. A reference SRT that is itself an old OCR rip [lntră, lartă-mă, SlM, VlP-uri] no longer teaches its
  own misreads.
- Romanian: the AI may not turn our Ie... into le... [Ieși became leși again in rc6]; a lone Ie [D-Ie -> D-le]
  is still fixed.

## 1.2.1-rc6

- **OCR history**: when an OCR read is compared with a reference SRT [the OCR window], the result is kept next
  to the app [ocr_learn, a folder for each language]:
  - every run, **kept for good**: lines wrong, word error rate with and without case, case-only lines, the lines
    the fixes and the AI put right and broke, and which steps broke them;
  - the **word mistakes of the last 50 tracks** of each language [every word read wrong with the right one];
    a new read of the same film and track takes the place of the old one. Lines the reference words another
    way [another translation] are left out.
  - **OCR history...** [subtitles page and OCR window]: the runs, the most common mistakes with and without the
    AI, and the learned fixes.
- **Learned OCR fixes**: a word read wrong in 2 films or more, the same way at least 4 times in 5, and never
  right as read [Ioc -> loc, D-Ie -> D-le] is fixed by itself in later reads of that language. A word the
  dictionary knows needs 3 films. A fix is dropped when the word is later read right, or the fix makes a
  right word wrong.
- Both are switches on the subtitles page [**Keep OCR results compared with a reference**, **Use learned OCR
  fixes**] and profile settings [ocr_learn, ocr_fixes]: on in RAZ Triangle, off in the stock profiles. Updates
  never touch the ocr_learn folder.
- **The window keeps working while the OCR reads** [Test OCR, Read to SRT now]: minimising and restoring it from
  the taskbar works again.
- Romanian: the rc5 I/l check of the AI was too strict ["Ioc", "Iui", "Iasă", "D-Ie" stayed]. Now only refused
  when our word is a real word and the AI's is not [Ieși -> Leși still refused].

## 1.2.1-rc5

Romanian, finishing the rc4 fixes after the third Kingsman run. Romanian tracks only.

- **"La" on a line that carries on the one before is "la" too** [the AI writes it with a capital: "De ce ai
  renunțat / la infanteria marină?", "J.B. E / la fel de pregătit"].
- **"Ia" after a capital or a number is "la"** ["E Ia 20 Ia sută" -> "E la 20 la sută"; it became "ia"].
- **"lggy" -> "Iggy"** keeps the AI's capital I [it became "iggy"].
- **The AI may not read our I as l** ["Ieși" became "Leși" and "leși"], unless its word is a word and ours is not.
  The l-to-I exception from rc4 now only works that way round [our small l, the AI's capital I].

## 1.2.1-rc4

Romanian polish after the second full Kingsman run. Romanian tracks only.

- **"Ia" on a line that carries on the one before is "la"** ["De ce ai renunțat / la infanteria marină?",
  "Uitați-l pe profesorul Arnold / la Universitatea Imperial"]: inside a subtitle, and on the first line when the
  subtitle before ends with a small letter or a comma. "Ia-i" and "Ia" after a full stop stay the verb.
- **A capital I after a hyphen is the pronoun l** ["nu-I rogi" -> "nu-l rogi", "Ia-I!" -> "Ia-l!"].
- **"EI" is "El"** [a capital and l read as I]; a small i is seldom read as I.
- **"E lipsă" stays two words** in the film names step too.
- **No swap toward a word the film uses often** ["fiind" no longer becomes "fund"]: Romanian words change their
  endings, so many real ones turn up only once.
- **The AI check lets through**: single letters joined by a hyphen ["nu-l", "s-o"], a word with l and I swapped
  ["lggy" -> "Iggy"], and our pieces joined where one piece is not a word ["NĂU C EALĂ" -> "NĂUCEALĂ"].
  Two real words still stay apart ["un furtun", "tipul ăsta"].

## 1.2.1-rc3

Romanian, from the first full film [Kingsman]. All of it runs only on Romanian tracks.

- **Lost accents fixed before anything else**: a word the dictionary does not know is tried with t as ț, s as
  ș, a as ă or â and i as î first ["Ati" -> "Ați", "multi" -> "mulți", "poti" -> "poți", "tin" -> "țin"]. Before, the
  last i or n was taken for an exclamation mark ["At!", "mult!", "ti!"], and the next word got a capital.
  Only l, I, 1 and | can be a misread ! now.
- **Split words joined only where Romanian allows it**: e, o, a and i are words ["E lipsă", "el e", "o cale"],
  and a short word next to a hyphen belongs to it ["și-o pune", "nu-i nimic", "O s-o", "să-l ucid"].
- **Words after a hyphen are left as read** [whisky-ul, RMN-ul, Big Mac-ul no longer become -ui], and the rare
  letter swaps are not used [biometric, and stay].
- **Abbreviations in capitals stay** ["IP", "RMN"]; only Romanian's small words lose their capitals ["NU" -> "Nu"].
- **A name of the film is only matched to words of four letters or more** ["Savile Row" no longer became
  "Savile Rox"].
- **"Ia" where a sentence starts stays** ["Ia loc.", "Ia banii ăștia", "Da. Ia să vedem!"]; the AI read it as "La".
- **The AI check is stricter**: a word the AI adds must be a real word in Romanian letters ["Violença",
  "Intrə", "Aṭi", "Adicaă", "espectaculos" are refused], and where our read is empty the AI is not used [it
  made up "Da." on empty pictures].

## 1.2.1-rc2

- **Romanian title-case fix only for real title-case misreads**: rc1 also lowercased a call sign made of
  ordinary words ["Aici Zero Unu Alfa."]. Now one of the capitalised words has to be a small word that is
  never part of a name [să, de, la, nu, mai, dar...], as in "Ce Să Înțeleg?".

## 1.2.1-rc1

- **Romanian subtitles read better** [these rules run only on Romanian tracks; English is unchanged]:
  - the AI's changes are taken word by word, not the whole line: a word where it only dropped the
    accents keeps ours [onorată], a word the dictionary does not know is left out [saă, the stray ă],
    and its real fixes still come in [soțului, înțelegeți]
  - "la" read as "Ia" after any word becomes "la" again, and a word starting with l read as I inside a
    sentence is fixed when only the l makes a word
  - Romanian abbreviations [dvs., dl., dna., nr., str., prof. ...] no longer end a sentence, so the next word
    keeps its small letter
  - ș counts as a letter OCR reads in the wrong case, like s: a subtitle that carries on after a comma
    ["cinci," / "Șase,"] gets its small letter back
  - a line read in title case ["Ce Să Înțeleg?"] goes back to normal case
  - Romanian's own short words [nu, da, ce, la, de, pe, să, că, în, și...] count as real words; with only the
    English list they looked like misreads to the AI check, and "Da! De ce?" could have had "De" turned
    into "Da"

- **The update question shows the release notes as plain text**: GitHub's Markdown [### headings, **bold**,
  links, tables] showed as raw symbols. It also says the AI OCR stays.
- **No window grows past the screen.** With a big UI size [a maximized main window], the update question
  grew taller than the screen and its Update and Cancel buttons were out of reach. Every window is now
  capped at the screen; the text of a question scrolls inside it, with the buttons always visible.
- **Questions and Setup and updates can be resized** by dragging their edges, like Task Manager; Setup and
  updates can be maximized too.

## 1.2.0

The biggest update so far. The release candidates below [rc1 to rc13] have every detail; in short:

- **New layout**: every group of settings has its own page [Files, Video, Denoise and grain, Audio,
  Subtitles, Output, Advanced, Encoding, App settings], with the file list beside each settings page.
- **Chunks side by side**: the film is encoded in chunks of about a minute at scene cuts, several at
  once, with resume per chunk. The preview reel, the estimate and the VMAF score come from real chunks a
  few minutes in, while the encode goes on.
- **The engine is PowerShell now** [the .bat only forwards a job], with one settings table for profiles,
  the queue and the job files.
- **Grain**: measured better [texture check, clump size, brightness balance, colour grain], the removal
  share moves per scene [Per scene, up to 10 points], and the grain put back always matches the denoise
  that runs.
- **Blu-ray subtitles to text**: Windows OCR with the Windows spell checker and the film's own words,
  SDH brackets, speaker tags and music notes; optional AI OCR [GLM-OCR through llama.cpp on the GPU];
  Test OCR, Read to SRT now and compare with a reference SRT.
- **Subtitle files**: SRT files next to the film are tracks, Add file... brings them from anywhere, old
  encodings are converted by themselves, and Convert to UTF-8... saves a UTF-8 copy.
- **Audio**: a surround check turns a fake 5.1 into stereo, and an optional second audio track.
- **GPU decode** per codec where the test found it faster, and Auto encodes side by side.
- **Sync**: sources with missing frames are filled to a steady frame rate, and audio that starts before
  or after the picture keeps that offset.
- **A live line** with the main stage, the subtitle reading and the audio side by side.
- **Updates** no longer copy the AI OCR folder [1.4 GB] into _update_backup.

## 1.2.0-rc13

- **New layout: every group of settings has its own page.** Files, Video, Denoise and grain, Audio,
  Subtitles, Output, Advanced, Encoding and App settings are tabs across the top. Files is the queue at
  full width with the source details under it; the settings pages use the whole window instead of a
  400-pixel column, and every page scrolls, so nothing is cut off [the Subtitles buttons were].
- **The file list beside every settings page**: it shows which files the page changes, and picking files
  there picks them in the queue too [Ctrl or Shift for several], so there is no going back to Files.
- **App defaults on the pages**: Video [default profile, GPU decode, encodes side by side, crop, preview
  scores], Denoise and grain [GPU device], Audio [language and audio defaults], Subtitles [AI OCR] and
  Output [folder, name, existing files]. They are the same settings as App settings and read the same
  file, so both always agree; on the pages they are saved at once.
- **Settings is now the App settings tab** [Save keeps the changes, Undo changes puts them back]. Setup
  and updates stays a window.
- **Advanced** holds the encoder options, the source details and the engine command.
- **The window moves when dragged from any empty spot**, not only the title bar.
- **OCR without the AI reads more:** a piece of a line that no word covers [a word Windows OCR left out]
  is cut out and read on its own and put back in its place ["We're looking...", "Hey, hey."]; a row or
  piece that gives nothing is tried again with hard edges and with thicker strokes ["No! No!"].
- **More OCR fixes, from a whole film:** a dialogue dash read as _ or a long dash; "Corne", "sorne",
  "carne" [the usual slips like rn for m now win over rarer ones]; "VVe"; mixed case ["EXCUSe", "YOU're",
  "It'S"]; "NO, we're not" and "OH, God!" in normal lines [abbreviations stay]; "I'l"; a full stop read as
  "-"; a lower-case word after a full stop.
- **The track teaches the fixes:** names it capitalises again and again ["Sully", "Nate"] are fixed where
  they were read in lower case, split ["N ate!"] or one letter off ["Sanm"]; small words it writes in
  lower case almost always lose a capital read by mistake ["back Of the room"].
- **The AI may fix the words our read could not:** where every word it changes was junk to us [not in
  the dictionary, not a name of the film, no digits] and every word it puts there is real, its read is
  used ["Qtlloe" -> "Chloe", "nr ns" -> "urns", "shall g." -> "Shall we?"]; it also settles a usual OCR
  slip between two real words ["carne" -> "came"] and puts back a lost full stop. Words our read and the
  dictionary agree on stay protected.
- From the whole-film test: "Captain Elcano" keeps its capital [a title before a name], a new sentence
  after "--" too; "the victor" is not the name Victor; a name with an s added ["Moncadas"] stays; "VVe";
  "Y our"; "sir" in lower case unless a name follows.
- From the second whole-film test: two-letter abbreviations the dictionary knows ["nr", "ns"] count as
  unreadable, so the AI can fix them ["urns"]; names with 's ["sully's"]; a second line that carries on
  the first is not a new sentence ["a sketch here / Of a pine tree"]; a lone "NO!" or "GO!" in a track
  that writes "No!" normally; "oh" opening a line.
- **AI OCR scales to the PC and runs alongside:** its reads go out while Windows OCR goes on, several at
  once on big graphics cards [19 GB+: 8 at once, 15 GB+: 6, 12 GB+: 4, 6-12 GB: 2, every line; reading
  every line, the pictures go out ahead of Windows OCR so the card always has the next one]; 3-6 GB cards and PCs without one
  [16 GB RAM, on the CPU] send only the lines our read is unsure of; smaller PCs use Windows OCR and the
  fixes only. The test header says which.
- **Both reads side by side:** Test OCR shows what Windows OCR read, the fixed read without the AI and
  the read with the AI [when it is downloaded] in one table. Read to SRT now offers the same table for
  every line of the track when it is done.
- Buttons lost their bottom line at UI sizes other than 100% [pixel rounding under the scaled layout,
  now off when scaled]; a little more room under the button rows.
- Long file names end in "..." in the file list and the queue; hovering shows the full path. The two
  cards on a page are the same height, and the Settings button is gone [the App settings tab replaces it].
- **Italics are read stood upright.** Each row's slant is measured; a slanted row is straightened and
  read again, and the better read [real words, ink covered] stays. Italic letters were behind most of the
  misses in the third whole-film test ["1/1/e're", "Qtlloe", "Yunm", "FatheE", lost full stops]. The AI
  gets the straightened picture too.
- **Punctuation from the ink:** small ink no word covers is read as . , : ; ! ? ... or quotes from its
  shape and place on the line ["seems pissed" -> "seems pissed.", "kid Don't" -> "kid: Don't"]; the last
  mark of a word is checked against the ink [a full stop read as a comma]; a dot inside a number is put
  back ["22" -> "2.2"].
- **A narrow letter left out** [a lone "I", the first letter of a line] is read together with the word
  beside it, which OCR reads far better than one letter alone ["really do." -> "I really do."].
- **Words the dictionary does not know are read again on their own**, bigger and upright, and the new
  read is kept when it is a real word close in shape.
- **More fixes from the third whole-film test:** an italic W read as 1/1/ or l/l/; ' ' for an opening
  quote and L' for a closing one [quotes pair up like brackets]; nm for m ["thenm", "Bubble Yunm"]; "n-I"
  for m ["then-I"]; I for l ["Iow"]; Q for a question mark ["SOQ"]; a letter and a full stop read as one
  capital ["FatheE"]; a with a ring for a with an accent ["Sebastiån" -> "Sebastián", outside the
  languages that have it]; fi for n with a tilde ["Pifia colada"]; "- GO!" beside a normal line.
- **The film's own words:** a real but rare word one shape slip from a word the film uses often is
  swapped ["We carne here" -> "We came here"]; a name the film mostly writes at the start of lines
  ["Chloe"] is learned, and an unknown word a few shapes off it is fixed ["Qtlloe?" -> "Chloe?"]; a line
  the film says twice gets the full stop it has the other time.
- **The AI check, toward every line:** the AI may add a word only where the ink shows something nobody
  read ["least?" -> "At least?"]; it may set the punctuation where ours saw ink it could not read; digits
  read for letters count as an OCR slip ["100k" -> "look"]; and where our two reads [plain and
  straightened] disagree, the one the AI agrees with wins.
- **From the fourth whole-film test** [plain OCR about 43 wrong lines down to 26, with the AI 7]: a
  line the film says twice only gets the other one's full stop on the last line of a subtitle ["You know
  what / Magellan..." stays]; a name is matched only through look-alike letters, not a letter added or
  dropped ["the Moncadas" stays]; a word read again may change only look-alike letters ["Aye" no longer
  becomes "Rye", "Yunm" not "Yuma"]; a comma becomes a full stop only at the end of a line ["Hey, guys"
  stays]; words in capitals are checked in lower case, as the Windows dictionary passes any word in
  capitals ["SOQ" -> "So?"]; an italic I read as / ["I like you. / really do."]; a row every usual way
  reads as nothing is tried bigger, smaller and thicker, and last with a helper word drawn in front of it
  ["No! No!", "Go!" were left out].
- **Refresh on the Subtitles page:** looks again for subtitle files next to the films in the queue, so a
  file deleted or added in the folder shows without closing the app. A kept file that is gone gives its
  place to the other read of the same track or back to the picture track it was read from. The selected
  film is looked at again whenever it is picked, and every film just before it is sent to the encode.
- **AI and non-AI reads have their own files:** Read to SRT now saves Film.eng.ocr.srt [Windows OCR and
  the fixes] or Film.eng.ai.srt [with the AI too; named for what really ran], with .sdh and .forced after
  them, so both can sit side by side. The list shows them as [file, OCR] and [file, OCR + AI]; a new read
  takes the place of the other one in the kept tracks, and by default only one of them is kept.
- **Text subtitles in the film are titled with the language only** ["English", "Romanian"], whether read
  by OCR or taken from a file; SDH and forced are the track's flags [hearing impaired, forced] instead of
  words in the title. Picture tracks kept as they are keep the disc's names.
- **Compare with a reference SRT** [Test OCR and Read to SRT now tables]: pick an SRT you trust for the
  same film; each line is matched by time and the window shows how many lines each column got wrong [as
  read, fixed without AI, with AI], the word and letter error rates, and the reference beside the lines.
  A reference line that repeats the one before it straight away [the disc shows it twice, our read once]
  is not counted as missed.
- **From the SDH whole-film test** [against a reference checked on the disc: about 147 wrong lines out of
  1,603 without the AI, 93 with it]:
  - a speaker or sound at the start of a line starts a sentence ["[Nate] what?" -> "[Nate] What?",
    "[sighs] come on" -> "[sighs] Come on"], and calls like "Hey" or "Hello" are never learned as names
    ["Hey, Hey" -> "Hey, hey", the song "Hello Hello Hello" no longer capitalises every "hello"];
  - the ] of a speaker read as a letter or a mark is put back ["[Natel Um", "[man! Sure", "[Nate1 yeah",
    "[man 11 Get out"], an end letter inside a sound is its bracket ["[bell tollsl" -> "[bell tolls]"],
    a mark or a lone letter before the bracket goes ["[panting!]", "[exhales I]"], "I groans!" is
    "[groans]", and (sounds) take the track's [ ] style;
  - **music notes:** a note at the start or end of a line is found from its shape [a solid head, a
    straight stem], whether OCR read it as "S", "9", "90", "uz" or nothing at all; the AI's read keeps them;
  - **an exclamation mark where the disc has a full stop** ["Hey!" for "Hey."] is checked against the ink:
    a real ! has its stroke over the dot, a full stop alone makes it "." [about 25 lines];
  - "wow." and other words whose capital looks like the small letter get it back at the start of a sentence;
    an l read as I inside a name ["ChIoe", "GoIdie"]; "de Ia Isla"; a word said twice ["No! Ng!"]; "GOI.";
    "1--2" ["I--?"]; "I--dey" ["Hey"]; "Hal" and "Awn" ["Ha!", "Aw."]; "SOQ" with a zero; "All, shit!";
    a broken-off word started again ["Fifty-fit--?" -> "Fifty-fif--?"]; a missing closing quote; "PA"
    inside a [sound] stays in capitals; a decimal point before a comma ["22," -> "2.2,"];
  - two reads with different words are no longer decided by punctuation ["Rye." over "Aye"];
  - where the AI's read is used, our dialogue dash and our "--" at the end of a line stay.
- **From the second SDH run** [with the AI 39 wrong lines out of 1,603, down from 93; plain OCR 81]: the
  exclamation-mark check now looks for an upright stroke above the final dot ["Hey." beside a y or a t was
  missed]; "[man 1]" keeps its 1; no closing quote after a comma; a dialogue line that carries on the
  subtitle before keeps its small letter; "[Nate1", "S0Q", "No! Ng!" and "GOI." are fixed [the Windows
  dictionary passes any word with a digit in it, and short abbreviations].
- **The grain removed now moves per scene.** The share chosen under GRAIN REMOVED [80% in RAZ Triangle] is
  the middle, and the new PER SCENE choice lets each scene move up to 5 or 10 points from it [off keeps one
  share for the whole film]. What moves it is what the plan measures: a scene's grain against the film's
  typical grain [grainier scenes lose more, cleaner ones keep more of their real texture], its brightness
  [dark scenes keep more, since heavy denoising in shadows blotches and real grain hides banding] and how
  fast it is cut [fast scenes lose a little more]. Neighbouring scenes stay within 4 points of each other,
  and the grain put back still matches what was removed. With +/-10 the shares run from about 70% [a clean,
  dark scene] to about 88% [a grainy, fast one]. The scan now also reads each frame's brightness; an older
  scan works without it until it is scanned again. The log gives the spread, and plan_shares.txt has every
  scene's share. Existing measured plans are analysed once more [the scan is reused].
- **The grain put back always matches the level that runs.** The plan used to even out one-scene flicker
  of a denoise level after working out the grain for it, so in those scenes the grain put back came from a
  level that never ran. Now the levels are evened out first and the grain follows. With PER SCENE on, the
  spike taming starts at 1.5 octaves instead of 1 [a grainy scene already loses more of its own grain, so
  it would end up flatter than the film]. The dark-tone correction [less grain put back in shadows, by what
  the low-light protection keeps] follows each scene's own leftover grain instead of the film's
  [plan_shares.txt now also has that figure]. Plans are analysed once more [the scan is reused].
- **OCR Test window: a "What changed it" column** lists which step changed which words ["word fixes:
  Natel->Nate]", "speaker tags: ...", "film names and case: ..."], so a wrong fix can be traced to its rule.
  The Windows dictionary check now treats any word with a digit as unknown in one place [ordinals and
  decades like "1st" and "80s" stay words], instead of each rule checking for it.
- **Settings:** the denoise and grain list settings [protection, skin, low light, removal, per scene,
  temporal radius, search area, grain shape, colour grain, scene keyframes, per-scene CRF, OCR mode] are
  defined once, with their values and defaults; profile reading and saving, the settings check, new queue
  items, the saved queue, the job file and the engine all read that one list. A hand-edited profile value in
  another case ["Fine"] is read as the list's own ["fine"].
- **The live line under the engine output shows several things at once.** The subtitle reading in the
  background no longer overwrites the scene scan or the encode progress [and the other way round]: the main
  stage stays on the left, background work like "Track 1: 300 of 1008" sits beside it, and each part goes
  away when its task finishes. Background work keeps its place until it ends [it went after a minute
  without news, so a long OCR track looked replaced by the scene scan]; the subtitle tracks report every 20
  subtitles, then the AI reads and "fixing the text"; the audio shows beside them too ["Audio: loudness
  40%", "Audio: encoding 63%", "Audio 2" for the second track], read from its progress files.
- **Sources with missing frames stay in sync.** Some WEB-DLs miss frames: their timestamps jump [1.5 s at
  10:49 and 16 smaller jumps, 4.5 s in all, in one film], and players simply hold the picture there. The
  encode counted frames one after another, so after each jump the picture ran ahead of the sound and the
  subtitles. L-SMASH Works did not fill those gaps even with a set frame rate, so the script now reads them
  from its index and fills them by repeating the frame before [a frame that shares a time with another is
  dropped]; the plan, the chunks and the grain tables all use the filled timing. Read once and cached; the
  log says how many frames were added.
- **Audio in sync when the source's picture and sound start at different times.** Where the video and
  each audio track start in the source is read once. The mux keeps that distance [every input of a mux
  starts at 0, so a track 0.3 s behind the picture lost its delay], and the preview reel and the probe clips
  cut their audio at the source time of each first frame [before, a source whose picture starts after its
  audio gave a reel with the sound early]. Reel clips are a whole number of frames with audio exactly as
  long. The log says when there is such an offset.
- **The grain table check works around a failing test encode.** When SVT-AV1 made no file with the film's
  grain shape, the plain table is measured and scaled the way the shaped table is built, then a run with
  fewer options; the test clip has even sizes. If every try fails, the line shows SVT-AV1's own error
  [before, its long banner filled the space and the reason was cut off].
- **Subtitle files in old encodings are converted by themselves.** A .srt next to the film in Windows-1250,
  ISO-8859-2/16, Windows-1251 or another code page, in UTF-16, or one already broken once and saved as UTF-8
  ["ºi", "þara", "sã"], goes into the film as proper UTF-8; Romanian s and t with a cedilla become the
  letters with a comma below. The encoding is found from the language and from how the letters read, so a
  file with no language in its name works too. The file next to the film is left as it is; the list shows
  what will be done ["[file, Windows-1250 -> UTF-8, s/t with a comma]"] and the log says it again. A
  reference SRT for the OCR compare is read the same way.
- **Add file... on the Subtitles page.** Any .srt from any folder [a download, a fan translation] can be
  added to the selected film, several at once. Its language, SDH and forced are guessed from the file name
  [ro, rum, romanian, eng, english, sdh, forced, ...] and, when the name says nothing, from the text
  [Romanian letters and common words of several languages; many [sounds] mark it SDH]. A small window shows
  the guess to confirm or change. The file is copied next to the film as Film.rum.srt [.sdh / .forced; .2
  when that name is already another file], kept at the end of the track list and muxed in the encode, with
  the encoding conversion above. The original is not touched.
- **Convert to UTF-8... on the Subtitles page.** Saves a UTF-8 copy of a subtitle file in an old encoding
  next to the film [Film.rum.utf8.srt, with a byte order mark so TVs and old players see it as UTF-8],
  for using it outside RazAV1. It converts the file selected in the list, or asks for files [several at
  once, from any folder]. The original stays; a file already in proper UTF-8 is left alone.
- **The live line's side parts use the same grey as the main stage** [they were dimmed].

## 1.2.0-rc12

rc11 plus fixes from its first test:

- **Test OCR side by side**: time, what Windows OCR read, what goes in the SRT after the fixes, and a note;
  changed or marked lines in yellow, with a switch to show only those.
- Words read in two pieces are joined ["He y." -> "Hey."], and at the start of a sentence a capitalised
  word is fixed too when it becomes an ordinary word ["Heyn" -> "Hey!", "Conne" -> "Come"]; names
  elsewhere stay as they are.
- **AI OCR check, from its first test:** the AI gives a two-line subtitle as one line, so almost every
  line was refused for "other lines"; its words are now split where ours break before the check. Where
  only punctuation or capitals differ, ours stays [the dictionary's "Hey!" over the AI's "Hey."]. A word
  Windows OCR left out ["We're looking for..."] is accepted when the picture's ink is wider than our
  letters, measured on the track's own cleanly read subtitles.
- Setup > AI OCR found no llama.cpp build: its newest builds are marked as pre-releases. It now takes the
  newest release that has the Windows Vulkan build.

## 1.2.0-rc11

- **Read to SRT now** [Subtitles page]: reads the whole selected picture track before the encode and saves
  it next to the film, named like the disc track: Film.eng.srt, Film.eng.sdh.srt, Film.rum.forced.srt. The
  file shows up in the subtitle list like any other track [English, English SDH, Romanian...], so it can be
  moved up or down and made the default; with Image subtitles on text only it takes the picture track's
  place [and its default]. Open it and fix it before the encode if you want. Press again to stop.
- **SRT files next to the film are tracks.** Any Film.<language>[.sdh][.forced].srt is listed, kept with
  the others and muxed in the chosen order with its language and title. A picture track that has its own
  file is not read again during the encode; picture tracks without one are read during the encode as in
  rc10. Text tracks read during the encode keep the disc's track name [no "[OCR]" added].
- **Dictionary fixes** with the spell checker built into Windows [no download]: an exclamation mark read
  as l, n or I at the end of a word ["crapl" -> "crap!", "shitn" -> "shit!"], single mixed-up letters
  [rn/m, cl/d, l/I...] when exactly one swap makes a real word, and words still not in the dictionary
  count as unsure [names with capitals are left alone].
- **Brackets in pairs** for SDH tracks: a [ read as C, (, { or l ["C engine revs]" -> "[engine revs]"], a ]
  read as J, l or ), a missing bracket, or a mixed ( ... ] pair [the track's own style wins].
- **Missed text read again.** Each subtitle is checked row by row: where the ink has no word over it [the
  start of a line left out, or nothing read], that row is read again on its own, 3x larger.
- **AI OCR** [optional, Setup > AI OCR, 1.4 GB]: GLM-OCR [Z.ai, MIT] on the GPU through llama.cpp's Vulkan
  build [AMD, NVIDIA, Intel] reads every subtitle a second time. Its text is used only when a check
  agrees: the same lines, no accent lost, mostly the same letters, no new word unless the ink shows one
  was left out, and a length that fits the picture. Otherwise our read stays and the line is marked [?].
  The test window shows each line where the AI was used or not, and why.

## 1.2.0-rc10

- **Blu-ray subtitles to text [OCR], on by default.** Picture subtitles [PGS] are read to SRT with the OCR
  built into Windows while the film encodes, so it costs no time. Each picture is cleaned before reading:
  the text colour and the outline are split by brightness, the text becomes black on white, 2x larger.
  Common OCR slips are fixed [| and l for I in English, cedilla s/t to comma-below s/t in Romanian], and
  lines with odd characters are counted as unsure in the log. Subtitles > Image subtitles: text only
  [default], text and the pictures, or the pictures as they are. The track keeps its language, title
  [+ "[OCR]"], default and forced flags. A track whose language Windows cannot read stays a picture, and
  so does everything if the mux with the text fails.
- **Test OCR on this track.** Subtitles page: select a picture track and press the button to see the
  first subtitles as text, with their times, before the encode.
- **Surround check.** With Channels on Auto, a 5.1 track [7.1 first folded to 5.1] is checked first
  in a quick low-rate pass [seconds for a film]: in 1-second steps, how often the surrounds carry sound of their own [not a
  copy of the fronts] and how often they have loud bursts. A 5.1 with almost silent or copied surrounds
  becomes stereo [smaller, nothing lost]; any real use of the surrounds keeps 5.1. The log says why.
  Keep and Stereo work as before.

## 1.2.0-rc9

- **GPU decode never stops a film.** A source the GPU cannot decode [Tears of Steel: lossless H.264, which
  GPUs do not decode] stopped with "the GPU driver doesn't support this hardware decoding". Now the CPU
  decodes it and the header says so. A test result from rc7 [one pass for both codecs] no longer turns
  GPU decode on: press Test GPU decode again.
- **Colour grain at most 60%** of the brightness grain [90% before]; colour noise shows more than
  brightness grain.
- **Texture check down to 0.5x** [0.65x before], for clean digital films full of texture.
- When the grain tables cannot be measured, the calibration line says why.

## 1.2.0-rc8

- **Estimates closer.** The sample chunks are now about every 7th [3 to 16] over the whole film, end credits
  included: rc7 left out the last 10%, so the credits counted like a busy scene [Resident Evil: 2.12 GB
  estimated, 1.72 GB real]. Every chunk still to do counts with the three sample chunks nearest to it,
  instead of the single nearest finished chunk. The time starts from the frames really done [running
  chunks too] over the last minutes; rc7 counted finished chunks only [62 fps estimated, 74 real].
- **Movie or TV episode.** Shorter than 70 minutes no longer makes a TV episode by itself [a 12-minute short
  film was taken for one]: it needs an episode name [S01E07, 1x07, Episode 7, E07], a season folder or
  other big videos in the same folder.
- **GPU decode per codec**, with a switch: Settings > Decode the source on the GPU: Auto, On or Off.
  Test GPU decode now gives a result for H.264 and HEVC separately [longer clips, each timed twice]. Auto
  uses the GPU where it is at least 0.7x as fast and a third lighter on the CPU [on a 12900F with an
  RX 7900 XT: HEVC yes, H.264 no, the CPU decodes H.264 about 3x faster]; On uses it wherever it works.
  The header says which decodes each film.
- **Default tracks.** The video and the main audio are always marked as default in the MKV; without a
  second audio track ffmpeg left the flag off, so MKVToolNix and some players saw no default track.

## 1.2.0-rc7

- **No more probes before the encode** [with VapourSynth]. The encode starts right after the plan with
  about every 10th chunk, spread over the film [3 to 12 of them]. When those are done, a few minutes in,
  the preview reel [the first 15 s of each, with audio], the size and time estimate and the quality score
  come from them, and the encode simply goes on with the rest. Nothing is encoded twice.
- **The question no longer stops the encode.** Preview ready: Skip file stops the film and deletes its
  chunks, Wait holds the chunks not started yet [the running ones finish], Encode or no answer goes on.
  Without VapourSynth the probes and the old pause stay.
- **Estimates from real chunks.** Size: every chunk still to do counts like the nearest finished one, so
  the estimate starts from the samples and gets closer with every chunk [the window shows how many it is
  from]. Time: the frames still to do at the speed of the last three minutes. The finished file's lines
  show the estimate made after the samples next to the real size and time.
- **Auto encodes side by side** adds one more encode while the CPU stays under 90%, the GPU under 92% and
  there is memory to spare [about 1.5 GB per encode up to 1080p, 4 GB above], then checks the next minute:
  not at least 4% faster, and it goes back and stays there for that film. Little free memory takes one
  away. What limits the speed [the CPU or the GPU denoise] goes into the log when it changes. A set number
  in Settings stays fixed; CPU mode low never adds.
- **Decode the source on the GPU** [Settings > Test GPU decode, then Decode the source on the GPU: Auto or
  Off]. The test decodes two short clips [H.264 1080p, HEVC 10-bit 4K] with L-SMASH Works both ways,
  checks the pictures are the same and that the CPU work drops by a third or more. Only then do the
  encodes use it [prefer_hw=3: NVIDIA, Intel, then D3D11VA, D3D12VA, Vulkan in newer builds].
- **Grain measurement, four improvements** [measured plans; films are measured again once]:
  - Texture check: the grain level is also read from frame differences of the untouched source, which
    have no texture in them. When that differs from the strength ladder, the split between grain and
    picture follows it [0.65x to 1.4x], so fine texture is no longer taken for grain and denoised away.
  - Strength per scene: every measured chunk has its own curve [8 chunks now, 6 before]. When grainier
    chunks clearly need more or less strength per unit of grain, each scene follows that trend.
  - Grain by brightness: the film's grain from shadows to highlights is measured and the grain tables
    follow it [against the mid tones, 0.4x to 2x], instead of the photon model's own balance.
  - **Colour grain** [Grain tab, new: Like the film or Off]: the film's grain in the colour planes is
    measured and put back in proportion, as AV1 colour grain. Off when the chroma denoise is off.
- **av-denoise is gone** [rc6]. KNLMeansCL stays the denoiser; a profile or queue that says av-denoise
  gets KNLMeansCL. A copy installed in the portable VapourSynth does no harm.
- Plans from rc6 and older are analysed again once [the scene scan is reused]. An edited plan has to be
  edited again.

## 1.2.0-rc6

- **av-denoise, a second GPU denoiser** [Grain tab: Denoiser > av-denoise; KNLMeansCL stays the default].
  It is av-denoise's NLMeans-HQ through VapourSynth: it follows motion and measures each scene's noise
  itself, luma and colour in one go, at 12-bit. Everything around it stays: the grain plan [still measured
  with KNLMeansCL], the grain put back, and the detail, skin and low-light protections. How hard it goes
  follows Grain removed [80% = 1.0, 95% = 1.23] times the GPU strength. Its preset [veryfast to veryslow,
  default fast] is in the GPU denoise section.
- **Settings > Install av-denoise**: downloads it from PyPI into the portable VapourSynth and tests it on
  the GPU [Vulkan]. Setting up VapourSynth again puts it in again. A file set to av-denoise without it
  installed gets a warning in the list and stops with the reason.
- **Test denoise speed** also measures av-denoise fast and base when it is installed, and uses a moving
  test picture instead of a flat one.
- **Per-scene CRF** is labelled a test: it stays in, off by default, to be improved after 1.2.0.


- **Per-scene CRF finishes**: after scoring, it stopped with "Cannot index into a null array". A loop
  variable had the same name as the settings it was working from [PowerShell ignores the case of names],
  so the settings were overwritten. All engine code was checked for the same kind of name clash.
- **Per-scene CRF trial about twice as fast**: 4 s samples instead of 8 s, and VMAF on every 3rd frame
  instead of every 2nd. rc4 took 11 minutes on a 54-minute episode [5 for the trial encodes, 6 for the
  scoring].
- Copy diagnostics shows names with letters like ō correctly [the engine output was read as ANSI].


- **Less GPU work per frame.** The protected areas [edges, skin, dim areas] get a mix of the source and
  the full denoise [55% of the denoise] instead of a second, lighter KNLMeansCL pass. The same idea, about
  40% less GPU work: rc3 showed the GPU at 100% holding the chunk encodes back. The dark-tone grain
  correction follows the mix.
- **Test denoise speed** [Settings, next to Find the fastest GPU]: frames per second the GPU denoise can
  feed the encoder with as many encodes at once as set, for the 1.1.1 denoise, the 1.2 one, and the 1.2
  one with smaller patches [s=3, a test only]. The encode cannot be faster than this number.
- **Per-scene CRF works**: rc3's trial gave the sample list to VapourSynth as a bare file name, which
  vspipe looks for in the script's own folder, so every chunk kept the profile's CRF. VapourSynth's
  messages of the trial are kept in its own file now.
- **Probe lines** are written when each probe is finished, with its time and how many are done [side by
  side they all looked finished at once].
- **Window**: tooltips wrap into a few lines instead of one long one; check box texts and headings wrap
  instead of being cut off; a list's chosen text that does not fit ends in an ellipsis; the Settings rows
  move to a second line when they do not fit [the Settings window is a little wider].


The speed and quality release of the 1.2.0 plan.

- **Encodes side by side.** The film is cut into chunks of about a minute at scene cuts [the starts of the
  grain plan's segments] and several chunks are encoded at once, each its own VapourSynth and SVT-AV1 with
  its slice of the timed grain table; the chunks are joined into one stream before the mux. Settings >
  Extras > Encodes side by side: Auto picks 2 on 8 threads, 3 on 16, 4 on 24, 6 above [one fewer in CPU
  mode low]; 1 encodes in one piece as before. Every encode gets a smaller --lp so they share the CPU.
  Needs VapourSynth; denoiser None and anime are cut through VapourSynth too.
- **Resume per chunk.** A stopped or crashed encode keeps every finished chunk: start the file again and
  only the missing chunks are encoded. A chunk is kept only when everything that shapes it is unchanged.
- **Per-scene CRF** [Video tab: Off, Smaller, Balanced, Better]. An 8 s sample of every chunk is encoded
  fast [preset 10] at the profile's CRF -3 and +3 and scored with VMAF against the denoised picture; each
  chunk gets the CRF that brings it to the film's typical quality [Balanced], a little below [Smaller] or
  above [Better], within the profile's CRF +-3. Chunks that band at the higher CRF [CAMBI 5 or more] never
  go above the profile's CRF. The probes use their chunk's CRF, so the estimate and the preview reel match.
  The CRFs are saved with the chunks and used again on a second run.
- **Probes side by side** with the chunks, so the probe step is faster and its speed predicts the encode.
- **Crop scan**: 80 clips per hour instead of 40, up to eight at a time; a shape must be seen in about 2%
  of the clips to count, so more clips do not let a few odd ones widen the crop.
- The progress line, the window's statistics and the window title follow all chunks together.


- The probe and scoring steps show their progress in the window again [the PowerShell engine of rc1 hid it].
- Adaptive encodes are named `..._Adaptive.mkv` instead of `..._ISO400-Adaptive.mkv`.

## 1.2.0-rc1

The foundation of 1.2.0: the same encodes as 1.1.1, on a program that is easier to build on. Nothing in
the picture or the audio changes.

- The engine moved from the batch file to PowerShell [lib\engine.ps1]. It reads the same job files and
  writes the same progress, results, logs and resume files, so the window, History and resume work as
  before. master_encode.bat only forwards a job to it. This is what chunked encoding, per-scene CRF and
  the target quality of the next releases build on.
- The program is split into files: av1_helper.ps1 starts it, lib\core.ps1 holds the shared code and
  helper tools, lib\engine.ps1 the encode, lib\setup.ps1 setup and updates, lib\gui.ps1 the window.
  The engine and the helper tools no longer load the window's code.
- The settings that are a choice from a list [audio format, channels, loudness, dialogue, second track,
  crop, existing output] are defined once, with their default, for the window and the engine.
- One version line per plan [plan_version.txt] replaces the three checks for older plans. A plan from
  1.1.1 is kept when it is still valid.
- The crop scan reads four clips at a time.
- Command lines quote folders that end with a backslash correctly.
- File names with an exclamation mark, & or brackets work [the batch engine could not take them].

## 1.1.1

The grain, audio and speed release: the grain put back now looks like the film's own, dark scenes keep
the film's grain level, audio keeps its dynamics, and every film takes less time around the encode.

**Picture**
- Grain shape: the grain put back clumps like the film's own, measured on the untouched source by
  comparing neighbouring frames in still areas. The AV1 grain filter draws it at no cost in bits;
  its strength is corrected for the filter's own gain. Grain shape setting: Like the film [default],
  Fine, Medium or Coarse clumps.
- Protected areas [detail, skin, dim areas] keep their detail but not their grain: they get a lighter
  denoise instead of the untouched source, and in dark tones the grain put back is lowered by what
  the protection keeps. Before, dark scenes could end with about 120% of the film's grain.
- Low-light protection for faces and colours in dim and coloured light; skin protection now covers
  dim faces and keeps skin's own colour, not only its texture.
- Grain removal goes to 95% and 100%; the grainiest scenes can reach level 9; grain spike taming
  keeps very grainy shots from jumping out.
- Workflow 4 [4K HDR to 1080p SDR] tonemaps inside VapourSynth [Hable, matched to ffmpeg's], so it
  gets the GPU denoise and the measured plan like every other workflow. hqdn3d is gone.

**Audio**
- Loudness in two passes [EBU R128]: one fixed gain to the target, so quiet and loud scenes keep their
  distance. Target -18 LUFS by default [-16 and -20 available]; the peak limiter runs at 4x the
  sample rate and holds -3 dBFS.
- Dialogue: Normal, Clearer [default, +2 dB centre] or Strong [+4 dB]. 7.1 to 5.1 uses a fixed matrix.
- Optional second audio track for a second language: the same encode as the main track or copied
  as it is, encoded next to the main track so it adds no time.

**Speed**
- The grain scan keeps one frame per second before the crop, scale and tonemap; the VapourSynth index
  is built in the background; probes need no lookup each; compiled helper code is cached; timing
  and source details no longer start extra processes.
- The window reads several files at a time when adding them, and a restored queue no longer reads
  every file again.

**Fixes**
- File names with letters outside plain ASCII [Shōgun, accented names] no longer fail at the
  video encode: SVT-AV1 gets an ASCII-only work path and the stream is moved back.
- Problems VapourSynth hits with a protection are shown as warnings and logged instead of skipped
  quietly; the window no longer fills errors.log while reading the engine's load file.

**Removed**
- The console mode [dropping files on master_encode.bat, presets.ini, last_settings.ini, Send To].
  Open RazAV1.cmd as before. Plus code that never ran, found in a full audit before this release.

<details>
<summary>Release candidates rc1 to rc9 and the test build, in detail</summary>

### 1.1.1 test build

Everything from rc1 to rc9, plus the faster pipeline below. Encodes come out the same as rc9; only the
time around them changes.

**Faster per film**
- The grain scan keeps one frame per second before the crop, downscale and HDR tonemap, not after, so
  workflows 3 and 4 no longer filter every frame of the film just to throw most of them away.
- The VapourSynth index of the source is built in the background from the start of each file, next to
  the crop scan and the plan, instead of holding up the plan step.
- The probes file carries each probe's denoise level and grain table, so the engine no longer starts the
  helper once per probe to look them up.
- The helper's C# parts are compiled once and kept in %LOCALAPPDATA%\RazAV1\types, instead of being
  compiled again by every helper process.
- The engine takes the source details the window already read [no second ffprobe pass], and workflow 4
  takes its tonemap peak from them too.
- Timing the steps no longer starts PowerShell [eight starts per film less].

**Window**
- Adding files reads up to six ffprobe answers at a time while the window keeps drawing.
- What ffprobe said about the queued files is saved with the queue [probe_cache.json], so restoring a
  queue at start no longer reads every file again; changed files are read again.
- The duplicate check uses a set of paths instead of comparing every new file with the whole queue.

### 1.1.1-rc9

**Workflow 4 [4K HDR to 1080p SDR]**
- The tonemap moved into VapourSynth [the same Hable curve and peak as ffmpeg's tonemap filter, checked
  against it to under one 8-bit step on average], so this workflow gets KNLMeansCL, the measured grain
  plan, protections and spike taming like every other one. It used hqdn3d on the CPU with the older
  film-relative plan before.
- hqdn3d is gone completely: its strength table, the denoise.cmd file every plan wrote, and the hqdn3d
  values in every probe lookup.

**Cleanup [no change to how other files encode]**
- The console mode is gone: dropping files on master_encode.bat, its menus, presets.ini,
  last_settings.ini and the Send To shortcut. The .bat now only runs jobs from the window [about 550
  lines less]. Open RazAV1.cmd as before.
- Removed code that never ran or did nothing: two unused functions, two ignored script parameters,
  the hidden Stop waiting button in Setup, a late audio start that could not be reached, unread source
  values, a profile load the job overwrote, and profile keys written into every job but never read.
- SCALE_W is worked out once; comments that described the old hqdn3d calibration were corrected.

### 1.1.1-rc8

**Denoise**
- Protected areas keep their detail, not their grain. Detail, skin and low-light protection used to
  bring back part of the untouched source, grain and all, while the grain put back assumed the full
  share had been removed. Dark scenes came out with about 120% of the film's grain [Shōgun's
  candle-lit scenes]. Protected areas now get a lighter denoise [57% of the scene's strength] in
  place of the source, and in dark tones the grain put back is lowered by what the low-light
  protection keeps, so dim scenes end at the film's own grain. Real grain kept in dim areas at the
  default 80%: 41% before, 31% now.
- 95% and 100% grain removal. Every scene gets proportionally stronger: on a typical film about 1.6
  times the strength at 95% and 2.3 times at 100%. 100% means as much as the measurement allows
  [98% of the grain energy], since all of it would flatten the picture with it.
- The strongest level [9] is open to the measured plan; the grainiest scenes stopped at level 8.
- Grain spike taming: shots more than an octave grainier than the film's typical scene get less grain
  put back [it grows half as fast past that point; ISO 5800 against a typical 500 becomes about 2300],
  so very grainy shots no longer jump out.
- Plans from before rc8, or made with another removal share, are analysed again [the scene scan and
  the grain measurement are reused].

### 1.1.1-rc7

**Picture**
- Skin keeps its colour, not only its texture. Skin protection used to work on brightness only, so
  the colour denoise still evened out the small redness changes across faces [about 15% less colour
  spread on a test frame], and skin came out a touch lighter and smoother than the source. Skin now
  keeps part of the source's colour as well [one and a half times its brightness share, 60% with the
  default protection]. Skin is a small part of most frames and colour is cheap to encode, so the
  size change should be small.

**Audio**
- The loudness default is now -18 LUFS [was -16]. Settings that still hold the old default move to
  -18 by themselves; -16 stays available and is kept when you pick it again.

### 1.1.1-rc6

**Fixes**
- Files with letters outside plain ASCII in the name or folder [Shōgun, Amélie, Ștefan as a user name]
  no longer fail at the video encode. SVT-AV1 reads its command line in the old Windows code page, so
  "Shōgun" reached it as "Shogun" and the path was not found. When a path has such letters, SVT-AV1
  now writes to an ASCII-only folder [RazAV1_work at the root of the output drive, otherwise in
  C:\Users\Public] and the finished stream is moved back, instantly on the same drive. The grain
  table goes the same way. Probes and the grain calibration use the same fallback when the user's
  TEMP folder has such letters.

### 1.1.1-rc5

**Audio**
- Optional second audio track, for a second language in the same file [for example the original plus a
  dub]. Audio tab > SECOND TRACK: Off [default], Same as the main track [the same Opus, loudness and
  dialogue steps, with its own channels] or Kept as it is [copied untouched]. WHICH TRACK picks it:
  automatic [the best track in another language than the main one, not commentary] or any track.
  Profiles: audio_second = off, same or copy.
- It encodes next to the main track, so it adds no time. The main track stays the default; both get
  their language. If the second track fails, the film is finished with the main track and a warning.
- The size estimate counts both tracks. Resumed encodes keep the second track.

### 1.1.1-rc4

**Picture**
- Clumped grain is no longer stronger than the film's. The clump filter raises the grain [on El Hoyo
  by about 18%] and nothing lowered it again, so the grain came out both bigger and stronger than
  rc2's. The grain tables are now lowered by the filter's own gain. The measured shape itself was
  right: drawn from its coefficients, the grain matched the film's clumps in every direction.
  Measured plans from rc3 are analysed again once [the scene scan is reused].

### 1.1.1-rc3

**Picture**
- Grain shape is measured on the untouched source. Grain changes from frame to frame while a still
  picture does not, so two neighbouring frames are compared in still, flat, mid-bright areas. rc2
  measured what a denoise took away, and a denoise mostly takes the fine part: the clumps stayed in
  the clean picture and were missed, so the grain came out too fine [El Hoyo measured 0.14; in tests
  this way finds grain like it at about 0.45]. Measured plans from rc2 are analysed again once [the
  scene scan is reused].
- The log names the shape honestly: slightly soft grain, medium clumps or coarse clumps.
- A protection VapourSynth cannot build [detail, skin, low-light] is now shown as a warning and
  written to the log and vs_error.txt. Before, it was skipped quietly.

**Audio**
- The peak limiter runs at 4x the sample rate and holds -3 dBFS. Opus turns peaks between samples
  into real peaks: on El Hoyo the centre channel reached +2 dBFS with the rc1 limiter. In a test on
  its loudest scene, the peak went from +0.8 to -0.6 dBFS.

**Fixes**
- The window read load.txt while the engine was writing it, which filled errors.log with sharing
  errors. It now reads without locking.

### 1.1.1-rc2

**Picture**
- Grain shape: the grain put back now clumps like the film's own. With the film's grain measurement,
  the grain alone [the source minus a strong denoise, on flat, mid-bright areas] is measured for how
  it follows its neighbours, and the grain tables get the AV1 grain filter [24 coefficients] that
  draws grain of the same size. Before, the grain was single-pixel noise that looked too fine on
  35mm films. It costs no bits: the player draws the grain. The grain amount is measured again with
  the new shape, so the amount put back stays right.
- Grain shape setting: Like the film [measured, default], Fine [single-pixel, as 1.1], Medium or
  Coarse clumps. Films with almost no grain, or with fine grain, stay Fine on Like the film. Measured
  plans made by 1.1 are analysed again once [the scene scan is reused], so their tables get the shape.
- Low-light protection: dim areas [about 2% to 32% above black] keep up to 35% of the source, in
  brightness and in colour. It goes by brightness, so faces and colours under red, blue or green
  light are covered too, where skin protection cannot see them. Nothing is brightened. The strong
  chroma denoise is softened there the same way, against blotchy colour in coloured light. Costs a
  little more in dim scenes.
- Skin protection covers dim faces: its floor went from about 12% to about 3% above black.
- New settings in the Denoise tab and profile keys grain_shape and knlm_lowlight, translated in all
  nine languages. The log shows the shape and the low-light protection.

### 1.1.1-rc1

**Audio**
- Loudness in two passes. The whole track is measured first [EBU R128], then raised or lowered by
  one fixed amount to the target, with a peak limiter at -2 dBFS. Quiet and loud scenes keep their
  distance; before, the single-pass loudnorm rode the level up and down and squeezed the film's
  dynamics. If the measurement fails, the old single-pass loudnorm is used and the log says so.
- Loudness target: -16 LUFS [default, as loud as 1.1.0], -18 or -20. Quieter targets leave more
  room for explosions, so less of the peaks is held back.
- Dialogue: Normal, Clearer [+2 dB on the centre channel, the new default] or Strong [+4 dB]. Only
  the centre channel is lifted, so music and effects stay as mixed. Stereo mixes made from 5.1 get
  the lift before the downmix.
- 7.1 to 5.1 uses a fixed matrix: the back and side surrounds both go into the 5.1 surrounds at
  -3 dB. Before, ffmpeg's automatic downmix decided.
- Opus frames are 20 ms [the encoder's default, a little more efficient] instead of 10 ms.
- The old extra gain of x1.4 before the loudness step is gone; the measured gain replaces it.
- The log has a Loudness line: the measured loudness, its range and the gain used.
- New settings in the Audio tab and in Settings > Defaults, profile keys audio_loudness and
  audio_dialogue, translated in all nine languages.

</details>

## 1.1.0

**Picture: measured denoise and grain**
- The film's grain is measured before the plan [on the GPU, once per film, cached], and so is the
  grain the grain tables really put back at the output size. Every scene gets the denoise strength
  that removes about 80% of its own grain, and the grain put back is what was removed. Clean films
  and clean scenes are left almost alone [new level 0 = no denoise].
- Grain removed: 60%, 70%, 80% [default] or 90% of each scene's grain. Less keeps more real texture;
  changing it needs no new measurement.
- Grain amount: 80%, 100% [default], 120% or 150% of the removed grain comes back as film grain
  synthesis.
- Detail protection [on by default]: edges and texture [hair, beards, fabric, eyes] keep up to half
  of the source, so denoising works mostly on flat areas like skies and walls.
- Skin protection [on by default]: skin-coloured areas of every skin tone keep part of the source,
  so faces keep their pores and texture.
- Colour noise is denoised a little harder than brightness.
- Denoise levels 0-9 on one fixed ladder; plans made by 1.0 are made again automatically [the scene
  scan is reused, so it is quick].
- Ordered dither after KNLMeansCL: faster, with no visible difference.

**GPU-only denoising**
- hqdn3d [CPU] is no longer a choice and the RAZ Triangle Classic profile is gone. Without
  VapourSynth, or when it fails on a film, the file stops with the reason instead of falling back to
  the CPU. Workflow 4 [HDR to SDR tonemap] still uses hqdn3d inside ffmpeg. The stock profiles need
  no GPU.

**Quality checks and estimates**
- Banding score [CAMBI] for every probe next to VMAF, on the picture without film grain. The source
  is scored too, so banding that is already on the disc is not blamed on the encode.
- The estimate shows the space saved, for example "~1.93 GB, 89% smaller".
- One probe now covers the opening minutes, and the size and time estimates are tuned on real encodes.

**Speed**
- The audio is encoded at the start of each film, while the analysis leaves CPU time free, so it no
  longer adds time at the end.
- vspipe gets the same CPU priority and efficiency-mode opt-out as the encoder.
- Load meter: CPU and GPU use next to the speed on the Encoding page.

**Window**
- Pause and Resume during an encode.
- Italian and Polish: nine languages in all, and every text in the window is translated now.
- The Encoding page shows the source size after the file name; the queue's Quality column shows
  banding; History shows banding and the real average speed [fps] of every encode.
- Denoise and grain tab: frames compared [d], search area [a], Grain removed, Protect detail and
  Protect skin can be set per file.
- Profiles: `preset_4k`, a separate preset for the 4K workflows.

**Fixes**
- Subtitles keep their language and name after they are picked, reordered and set as default;
  chapter names are kept too.
- The Simple view quality choices and the GPU strength labels can be translated.

## 1.0.1

- Fixed: 4K HDR10/HLG passthrough failed on every probe with SVT-AV1 4.3 [the encoder refused an
  option it no longer has], and the failure was counted as a success, so the size and time estimates
  were wrong. `--enable-hdr` is now only passed when the encoder still supports it.
- A probe that produces no video now counts as failed and shows the encoder's own error message.
  When every probe fails, the full encode does not start.
- Translations of the window: Romanian, Spanish, French, German, Portuguese (Brazil) and Russian
  [AI-translated, corrections welcome]. Pick one in Settings > Appearance > Language.
- Keyboard: Delete removes the selected files, Alt+Up/Down moves them, Ctrl+O / Ctrl+Shift+O add
  files or a folder, Ctrl+1 / Ctrl+2 switch between the Files and Encoding pages.

## 1.0.0 (first public release)

The first public version of RazAV1 (developed privately as "AV1 Master Encoder").

**Encoders and profiles**
- SVT-AV1, SVT-AV1-Essential and SVT-AV1-HDR, each compiled from its own source with its own update
  check and rollback (official Windows builds as a fallback for the forks).
- Profiles: RAZ Triangle (tuned, GPU denoise), RAZ Triangle Classic (CPU denoise) and a stock profile
  for every encoder. **Save as...** makes your own.
- First start asks for tuned or plain AV1 as the default.

**Picture**
- Crop scan over the whole film that keeps changing aspect ratios.
- Adaptive plan: a denoise level and a grain ISO per scene, gradual changes between scenes, editable
  on a timeline.
- Denoising with KNLMeansCL on the GPU (fixed strength per level, or measured on each film) or hqdn3d.
- SVT-AV1 compiles with Visual Studio 2019 (MSVC) or 2022 (Clang; built without its AVX-512 code
  there, AVX2 is used, quality is the same).
- Grain tables made by the app: a port of libaom's photon noise generator, any output size, 14 ISO
  steps from 100 to 6400, SDR, HDR10 and HLG. Your own `.tbl` files still come first.
- Scene cut detection that adapts to motion and ignores flashes; optional keyframes on scene cuts.
- Workflows for 1080p films, TV episodes, 4K to 1080p, HDR to SDR tonemapping, anime and 4K passthrough.

**Preview and encoding**
- Probes over the whole film: preview reel, size and time estimate, VMAF per probe, before the full encode.
- Audio in parallel: Opus (5.1, 7.1 or stereo, automatic or custom bitrate, EBU R128 loudness) or copy.
- Subtitles: choose tracks, order and the default track; fonts are kept.
- Output folder, file name pattern and existing-file rule.
- The engine refuses to encode a file whose settings it cannot read, instead of using blank settings.

**Window**
- Files and Encoding pages, settings in tabs (Video, Denoise and grain, Audio, Subtitles, Output,
  Source, Advanced, Command), tabs marked when they differ from the profile, reset per tab.
- Simple and Advanced views, warnings for choices that make little sense.
- Live engine output with size, time left, speed and bitrate; History with the space saved.
- Graphite dark theme, a UI size that follows the window, resizable panels and columns.
- Settings > Defaults for audio, crop and output across all profiles.
- Update check and one-click **Update now**, Copy diagnostics, language files for translations.

## Before 1.0 (private versions, as "AV1 Master Encoder")

**v7** - KNLMeansCL calibrated per film against the hqdn3d levels, VMAF scores for the probes, engine
output, live size/time/speed and abort inside the window, grain plan editor.

**v6** - Portable folder with automatic setup: ffmpeg, VapourSynth and SVT-AV1 compiled locally.

**v5** - The window, profiles, KNLMeansCL denoising on the GPU.

**v4.3** - From one file to a queue.
- Drop several files or whole folders; each gets its own crop, plan and audio pick, with no
  questions in between. "Send To" menu entry.
- Presets file and last settings, a start screen and a ready screen that carry on by themselves.
- Source detection (SDR, HDR10, HLG, Dolby Vision) with a suggested workflow, and warnings when the
  chosen workflow doesn't fit the file.
- New workflows: 4K SDR kept at 4K, and 4K HDR10/HLG passthrough with the mastering display and
  light levels kept. HDR grain tables.
- Audio track picked automatically (preferred language, no commentary, most channels).
- Resume after a crash: a finished video stream is reused, only audio and mux are redone.
- Smart probe placement: no intro or end credits, probes start on scene cuts, every denoise level
  covered. Encode time estimate next to the size estimate.
- A log file per encode, optional subtitles and fonts (with a retry without them if the mux fails).
- CPU mode (max, normal, low), sleep or shutdown when the queue is done, a notification at the end.

**v4.2** - Adaptive mode: the film is split into scenes, each gets a denoise level (1-5) and a grain
tier, applied with timed hqdn3d commands and a timed grain table. The plan can be reused or edited
in Notepad, and the probes use the settings of the scene they land in.

**v4.1** - Analysis pass that measures brightness and scene cuts across the film (report only), the
groundwork for the adaptive mode.

**v4.0** - ISO 200 grain table. The audio's real channel layout is read: 7.1 and 6.1 become 5.1,
5.0, stereo and mono keep their shape, with the downmix before loudness normalisation and a channel
check after the encode. Audio progress in percent. Grain tables picked by the output size.

**v3.4.2** - Crop scan over the whole film (40 short clips per hour) that keeps every aspect ratio,
so mixed-ratio films keep their full picture.

**v3.4.1** - Checks before starting (encoder, ffmpeg, the tonemap filter), audio track choice, crop
detection, the source frame rate kept, a denoise strength per grain profile, audio encoded in
parallel with the video, a confirmation after the preview, the real size and time at the end, and
the temporary streams kept when something fails.

**v2.5.4** - The first version: a script to drop a film on. Five workflows (1080p film, TV episode,
4K to 1080p, 4K HDR/Dolby Vision to 1080p SDR with tonemapping, anime), hqdn3d denoising, ISO 400
and ISO 800 grain tables, CRF 30 or 26, SVT-AV1 preset 5, six probes per hour with a size estimate
and a playable preview reel, Opus 5.1 audio with loudness normalisation.
