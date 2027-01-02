import 'package:material_ui/material_ui.dart';

/// Regelblätter für die Spiele: Überschrift und Text je Abschnitt.
const gameRules = <String, List<(String, String)>>{
  'offskat': [
    ('Aufbau', 'Zwei Spieler, 32 Karten. Jeder hat acht Stapel: unten eine verdeckte, darauf eine offene Karte.'),
    ('Ansage', 'Vorhand sieht zuerst nur vier ihrer offenen Karten und sagt Trumpf an: Kreuz, Pik, Herz, Karo oder Grand (nur Buben). Danach wird alles aufgedeckt, Vorhand spielt aus.'),
    ('Stiche', 'Gespielt werden nur offene Karten. Bedienen ist Pflicht wie beim Skat. Nach jedem Stich werden freigewordene verdeckte Karten umgedreht. Der Stichgewinner spielt aus.'),
    ('Gewonnen', 'Wer angesagt hat, braucht 61 von 120 Augen (Ass 11, Zehn 10, König 4, Dame 3, Bube 2).'),
    ('Wertung', 'Grundwert (Karo 9, Herz 10, Pik 11, Kreuz 12, Grand 24) mal Spitzen plus 1, je plus 1 für Schneider und Schwarz. Gewonnen zählt der Wert, verloren wird der doppelte Wert abgezogen. Die Vorhand wechselt von Spiel zu Spiel.'),
  ],
  'skat': [
    ('Ziel', 'Drei Spieler, 32 Karten, jeder bekommt 10, zwei liegen im Skat. Einer spielt als Alleinspieler gegen die beiden anderen. Gewonnen hat er, wenn er mindestens 61 von 120 Augen holt (Ass 11, Zehn 10, König 4, Dame 3, Bube 2, die Übrigen 0). Bei Null gewinnt er, wenn er keinen Stich macht.'),
    ('Reihenfolge', 'Links vom Geber sitzt Vorhand und spielt die erste Karte aus. Danach kommt Mittelhand, der Geber ist Hinterhand. Gereizt wird zuerst zwischen Mittelhand (sagt) und Vorhand (hört), dann zwischen dem Sieger und Hinterhand.'),
    ('Reizen', 'Wer sagt, nennt einen Reizwert: 18, 20, 22, 23, 24, 27, 30, 33, 35, 36, 40, 44, 45, 46, 48, 50 und so weiter. Wer hört, sagt „Ja“ oder „Weg“. Wer „Weg“ sagt, ist raus. Der Reizwert muss am Ende vom Spielwert gedeckt sein, sonst ist das Spiel überreizt und verloren. Passen alle, darf Vorhand mit 18 spielen oder einpassen; eingepasst zählt das Spiel, bringt aber keine Punkte.'),
    ('Skat und Hand', 'Der Alleinspieler nimmt den Skat auf und drückt zwei Karten (deren Augen zählen für ihn). Oder er spielt „Hand“ und lässt den Skat liegen. Das bringt einen Mehrwert und erlaubt die Ansagen Schneider und Schwarz.'),
    ('Spielarten', 'Kreuz (Grundwert 12), Pik (11), Herz (10), Karo (9): die vier Buben und die gewählte Farbe sind Trumpf. Grand (24): nur die vier Buben sind Trumpf. Null (23, Null Hand 35): kein Trumpf, Reihenfolge A, K, D, B, 10, 9, 8, 7, der Alleinspieler darf keinen Stich machen. Null sagst du nur an, wenn sein Wert deinen Reizwert deckt.'),
    ('Stichregeln', 'Bedienen ist Pflicht: Wird Trumpf gespielt, musst du Trumpf (auch einen Buben) legen, sonst die angespielte Farbe. Kannst du nicht bedienen, legst du beliebig. Der höchste Trumpf gewinnt, sonst die höchste Karte der angespielten Farbe. Trumpfreihenfolge: Kreuz-, Pik-, Herz-, Karo-Bube, dann A, 10, K, D, 9, 8, 7 der Trumpffarbe. Der Stichgewinner spielt aus.'),
    ('Spielwert', 'Grundwert mal Multiplikator. Multiplikator: Spitzen („mit“ oder „ohne“ so viele Buben, die in Folge ab Kreuz-Bube da sind oder fehlen; im Farbspiel zählen die Trümpfe der Farbe weiter) plus 1 für das Spiel, plus 1 für Hand, plus 1 für Schneider (Alleinspieler mindestens 90 Augen), plus 1 für Schwarz (alle Stiche), plus je 1 für angesagtes Schneider und Schwarz. Verliert der Alleinspieler mit höchstens 30 Augen (Schneider) oder ganz ohne Stich (Schwarz), erhöht sich der Wert ebenso. Schneider und Schwarz darfst du nur bei Hand ansagen.'),
    ('Wertung (Turnier)', 'Gewonnen: 50 Punkte plus Spielwert. Verloren: minus 50 und minus der doppelte Spielwert; beide Gegenspieler bekommen je 40 Punkte. Ist das Spiel überreizt, wird mit dem kleinsten Vielfachen des Grundwerts verloren, das den Reizwert erreicht. Die Spielliste läuft über mehrere Spiele; der Geber wechselt jedes Mal.'),
    ('Bedienung', 'Beim Reizen tippst du auf die Knöpfe. Im Spiel sind die spielbaren Karten leicht angehoben, die übrigen blass. Zum Drücken tippst du zwei Karten an und dann auf „Drücken“. Beim Ansagen wählst du die Spielart (bei Hand vorher optional Schneider oder Schwarz). Die Bestenliste führt jedes Spiel mit Wert und Punkten.'),
  ],
  'backgammon': [
    ('Ziel', 'Bringe als Erster alle 15 Steine in dein Heimfeld und spiele sie dann aus. Weiß zieht von Punkt 24 nach 1 (Heimfeld 1–6), Schwarz von Punkt 1 nach 24 (Heimfeld 19–24). Die Zahlen am Brett gelten aus deiner Sicht.'),
    ('Würfeln und Ziehen', 'Du würfelst zwei Würfel und ziehst mit jedem Würfel einen Stein um die Augenzahl, oder einen Stein nacheinander um beide Zahlen. Ein Pasch zählt vierfach. Du musst so viele Würfel spielen wie möglich; kannst du nur einen spielen, dann den größeren.'),
    ('Sperren und Schlagen', 'Auf einem Punkt mit zwei oder mehr gegnerischen Steinen darfst du nicht landen. Steht dort genau ein gegnerischer Stein (Blot), wird er geschlagen und kommt auf die Bar.'),
    ('Bar', 'Hast du einen Stein auf der Bar, musst du ihn zuerst wieder ins gegnerische Heimfeld würfeln. Ist der Eintrittspunkt gesperrt, verfällt dieser Würfel. Solange einer auf der Bar liegt, darfst du nichts anderes ziehen.'),
    ('Ausspielen', 'Erst wenn alle deine 15 Steine im Heimfeld stehen, darfst du sie ausspielen: mit der genauen Augenzahl, oder mit einer größeren Zahl vom hintersten Stein, wenn dahinter nichts mehr steht.'),
    ('Gammon und Backgammon', 'Hat der Verlierer noch keinen Stein ausgespielt, ist es ein Gammon (doppelter Sieg). Steht dann noch ein Stein von ihm auf der Bar oder im Heimfeld des Siegers, ist es ein Backgammon (dreifacher Sieg). Die Bestenliste zählt Gammon-Siege extra.'),
    ('Beginn', 'Jeder würfelt einen Würfel, wer höher würfelt, beginnt mit beiden Augen. Einen Doppelwürfel gibt es in dieser Fassung nicht.'),
    ('Bedienung', 'Würfel antippen zum Würfeln. Dann einen Stein (Punkt) antippen: grüne Punkte zeigen, wohin er ziehen darf, auch mit beiden Würfeln zusammen. Ziel antippen, fertig. Die Pfeiltaste nimmt Züge in der laufenden Runde zurück; Tipp zeigt einen Zug. Liegt ein Stein auf der Bar, ist er gleich ausgewählt. Rechts ist die Ablage fürs Ausspielen.'),
  ],
  'schach': [
    (
      'Ziel',
      'Setze den gegnerischen König schachmatt: Er steht im Schach (wird angegriffen) und kann weder ausweichen, noch den Angriff schlagen, noch abschirmen. Weiß beginnt, danach ziehen beide abwechselnd.',
    ),
    ('Bauer', 'Zieht ein Feld geradeaus, aus der Grundstellung auch zwei. Schlägt schräg ein Feld vorwärts. Auf der letzten Reihe wird er zu Dame, Turm, Läufer oder Springer (du wählst).'),
    ('Turm (T)', 'Zieht und schlägt beliebig weit geradeaus, waagerecht oder senkrecht.'),
    ('Läufer (L)', 'Zieht und schlägt beliebig weit schräg und bleibt dabei immer auf der Feldfarbe.'),
    ('Dame (D)', 'Zieht und schlägt wie Turm und Läufer zusammen: beliebig weit gerade oder schräg.'),
    ('Springer (S)', 'Zieht in L-Form: zwei Felder in eine Richtung, eines quer dazu. Er darf als Einziger über andere Figuren springen.'),
    ('König (K)', 'Zieht ein Feld in jede Richtung. Er darf nie auf ein bedrohtes Feld ziehen.'),
    ('Rochade', 'König und Turm tauschen in einem Zug: Der König geht zwei Felder zum Turm hin, der Turm springt auf die andere Seite des Königs. Erlaubt nur, wenn beide noch nicht gezogen haben, dazwischen nichts steht und der König nicht im Schach steht oder über ein bedrohtes Feld zieht. Zum Ausführen ziehst du den König zwei Felder.'),
    ('En passant', 'Zieht ein gegnerischer Bauer zwei Felder und steht dann neben deinem Bauern, darfst du ihn im nächsten Zug schlagen, als hätte er nur ein Feld gezogen.'),
    ('Schach', 'Wird dein König angegriffen, musst du das sofort beenden: ausweichen, den Angreifer schlagen oder abschirmen. Dein Zug darf den eigenen König nie im Schach lassen.'),
    ('Remis', 'Unentschieden gibt es bei Patt (der Spieler am Zug kann nicht ziehen, steht aber nicht im Schach), bei dreimal derselben Stellung, nach 50 Zügen ohne Bauernzug oder Schlagen, bei zu wenig Material zum Mattsetzen oder wenn beide Spieler es vereinbaren.'),
    ('Notation in der Zugliste', 'K König, D Dame, T Turm, L Läufer, S Springer; Bauern ohne Buchstaben. x = schlägt, + = Schach, # = Matt, O-O = kurze Rochade, O-O-O = lange Rochade, =D = Umwandlung in eine Dame.'),
    ('Bedienung', 'Figur mit dem Finger auf das Zielfeld ziehen oder erst die Figur und dann das Zielfeld antippen. Punkte zeigen die erlaubten Ziele. Tipp zeigt einen Zug, die Pfeiltaste nimmt den letzten Zug zurück.'),
  ],
  'dame': [
    (
      'Ziel',
      'Schlage alle gegnerischen Steine oder nimm ihnen alle Zugmöglichkeiten. Wer nicht mehr ziehen kann, hat verloren. Weiß beginnt.',
    ),
    ('Spielfeld', 'Gespielt wird nur auf den dunklen Feldern. Jeder hat zu Beginn 12 Steine auf den drei Reihen vor sich.'),
    ('Stein (Mann)', 'Zieht ein Feld schräg vorwärts auf ein freies dunkles Feld.'),
    ('Schlagen', 'Ein Stein springt schräg über einen gegnerischen Stein auf das freie Feld dahinter und nimmt ihn vom Brett. Männer dürfen auch rückwärts schlagen.'),
    ('Schlagzwang', 'Wer schlagen kann, muss schlagen. Gibt es mehrere Möglichkeiten, darfst du frei wählen. Ein begonnener Zug wird mit weiteren Sprüngen zu Ende geführt, solange es geht. Mit Mehrfachsprüngen tippst du die Zwischenfelder nacheinander an.'),
    ('Dame', 'Ein Stein, der die letzte Reihe erreicht, wird Dame. Das gilt nur, wenn der Zug dort endet. Die Dame zieht beliebig weit schräg vor und zurück und schlägt aus der Ferne: Sie springt über einen gegnerischen Stein, auch mit freien Feldern dazwischen, und landet auf einem beliebigen freien Feld dahinter.'),
    ('Remis', 'Unentschieden bei dreimal derselben Stellung oder wenn lange nur Damen ohne Schlagen gezogen werden.'),
    ('Zugliste', 'Ein Strich (c3-d4) ist ein einfacher Zug, ein Doppelpunkt (c3:e5) ein Schlagzug mit allen Landefeldern.'),
    ('Bedienung', 'Stein mit dem Finger ziehen oder erst den Stein, dann das Zielfeld antippen. Bei Schlagzwang sind die Steine, die schlagen müssen, grün unterlegt.'),
  ],
  'schebulon': [
    ('Ziel', 'Sammle in 13 Runden mehr Punkte als die anderen. Jeder Spieler hat einen Block mit 13 Feldern; in jeder Runde trägst du genau ein Feld ein.'),
    ('Zug', 'Du würfelst mit fünf Würfeln, bis zu dreimal. Nach jedem Wurf tippst du die Würfel an, die du behalten willst, und würfelst den Rest neu. Du darfst jederzeit früher aufhören.'),
    ('Eintragen', 'Danach wählst du frei ein noch offenes Feld im Block. Das Feld zeigt dir in grau, wie viele Punkte der Wurf dort bringen würde. Tippe es an und bestätige mit „Eintragen“. Passt der Wurf nirgends, musst du trotzdem ein Feld mit 0 Punkten streichen.'),
    ('Obere Felder', 'Einser bis Sechser: Es zählen nur die Würfel mit dieser Augenzahl. Wer in diesen sechs Feldern zusammen mindestens 63 Punkte hat, bekommt 35 Punkte Bonus.'),
    ('Untere Felder', 'Dreierpasch und Viererpasch: mindestens drei bzw. vier gleiche Würfel, alle Augen zählen. Full House: drei gleiche und zwei gleiche, 25 Punkte. Kleine Straße: vier in Folge, 30 Punkte. Große Straße: fünf in Folge, 40 Punkte. Schebulon: fünf gleiche, 50 Punkte. Chance: alle Augen zählen.'),
    ('Ende', 'Wenn alle Blöcke voll sind, gewinnt, wer die meisten Punkte hat. Bei Gleichstand gewinnen mehrere.'),
    ('Mitspieler', 'Bis zu vier Spieler, Menschen und Computer gemischt. Die Computergegner gibt es in drei Stufen.'),
  ],
  'ludo': [
    ('Ziel', 'Bringe als Erster alle vier Figuren einmal um das Brett und ins Ziel in der Mitte.'),
    ('Start', 'Jeder Spieler hat vier Figuren im Haus seiner Farbe. Eine Figur kommt nur mit einer 6 auf das Startfeld. Mit einer 6 darfst du außerdem nochmal würfeln.'),
    ('Ziehen', 'Würfle und ziehe eine Figur um die gewürfelte Zahl im Uhrzeigersinn. Kannst du ziehen, musst du ziehen. Ohne passenden Zug ist der nächste dran. Hast du keine Figur auf dem Brett, darfst du dreimal würfeln, um eine 6 zu bekommen.'),
    ('Schlagen', 'Landest du auf einem Feld mit einer fremden Figur, geht diese zurück ins Haus. Auf dem eigenen Startfeld stehende Figuren sind nicht sicher: Wer dort landet, schlägt sie.'),
    ('Eigene Figuren', 'Zwei eigene Figuren dürfen nicht auf demselben Feld stehen. Die Startfelder musst du freimachen, wenn du eine neue Figur setzen willst.'),
    ('Ziellinie', 'Hast du das Brett umrundet, biegst du auf die Zielgerade deiner Farbe ab. Ins Ziel kommst du nur mit der genauen Augenzahl.'),
  ],
  'sperrstein': [
    ('Ziel', 'Bringe als Erster eine einzige deiner vier Figuren ins Ziel (goldener Stern oben). Die anderen drei helfen dir unterwegs oder halten die Gegner auf.'),
    ('Start', 'Alle Figuren warten im Haus der eigenen Farbe. Das Haus zählt als ein Schritt vor dem Startfeld in der untersten Reihe: Mit jeder Zahl darfst du eine Figur einsetzen und die übrigen Schritte gleich weiterziehen.'),
    ('Ziehen', 'Würfle und ziehe eine Figur genau so viele Felder weit, wie der Würfel zeigt. Du darfst die Richtung an jeder Kreuzung wählen, aber kein Feld in einem Zug zweimal betreten. Tippe erst die leuchtende Figur an, dann das Zielfeld. Es gibt keinen zweiten Wurf nach einer 6.'),
    ('Überspringen', 'Figuren, eigene und fremde, darfst du überspringen. Auf einer eigenen Figur darfst du nicht landen.'),
    ('Schlagen', 'Landest du auf einer fremden Figur, muss sie zurück ins Haus.'),
    ('Sperrsteine', 'Sperrsteine darfst du nicht überspringen. Du darfst nur genau auf ihnen landen. Dann nimmst du den Stein mit und setzt ihn auf ein beliebiges freies Feld, nur nicht in die unterste Reihe und nicht auf das Ziel. Setze ihn dorthin, wo er einen Gegner am meisten bremst.'),
    ('Ins Ziel', 'Das Ziel erreichst du nur mit der genau passenden Augenzahl. Vor dem Ziel liegt ein Tor. Steht dort ein Sperrstein, musst du genau auf ihm landen, um ihn wegzunehmen.'),
    ('Kein Zug', 'Gibt es mit der gewürfelten Zahl keinen Zug, ist der Nächste dran.'),
    ('Am Tisch', 'Liegt das Tablet zwischen den Spielern, dreht sich das Brett mit Würfel und Hinweis zum Spieler am Zug. Zu zweit sitzt ihr gegenüber, zu dritt und viert rundum. Bei Computerzügen dreht es sich nicht.'),
  ],
};

/// Regelblatt als eigene Seite.
Future<void> showGameRules(BuildContext context, String game, String title) {
  final rules = gameRules[game] ?? const [];
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text('Regeln: $title')),
        body: ListView(
          key: const Key('rules-sheet'),
          padding: const EdgeInsets.all(16),
          children: [
            for (final r in rules) ...[
              Text(r.$1, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(r.$2, style: const TextStyle(fontSize: 15, height: 1.35)),
              const SizedBox(height: 14),
            ],
          ],
        ),
      ),
    ),
  );
}
