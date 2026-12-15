import 'package:material_ui/material_ui.dart';

/// Regelblätter für die Spiele: Überschrift und Text je Abschnitt.
const gameRules = <String, List<(String, String)>>{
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
