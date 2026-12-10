package app.asechka.android;

import android.app.*;
import android.content.*;
import android.graphics.Color;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.*;

/** Scoreboard & Cozy Mini-Games (Photo Memory Match, Know Us Quiz, Wordle Duel) for Android Games tab. */
final class CozyGamesDialog {
  private static final String[] COUPLE_WORDS = {
    "HEART", "SWEET", "STARS", "BLOOM", "HONEY", "SMILE", "DREAM", "LAUGH",
    "SPARK", "MAGIC", "PEACH", "LILAC", "CLOUD", "MUSIC", "LIGHT", "CHARM",
    "ANGEL", "DANCE", "PEACE", "BLISS", "ADORE", "TRULY", "YOURS"
  };

  static void mountSection(MainActivity activity, ApiClient api, GamesClient client, LinearLayout parent) {
    Ui ui = new Ui(activity);
    SharedPreferences prefs = activity.getSharedPreferences("cozy-games", Context.MODE_PRIVATE);
    int asnatWins = 0, youssefWins = 0, ties = 0;
    for (JSONObject r : client.rooms.values()) {
      if (!"finished".equals(r.optString("status"))) continue;
      JSONObject s = GamesData.state(r);
      Object w = s.opt("winner");
      if ("draw".equals(w)) ties++;
      else if (w instanceof Number) {
        JSONArray players = GamesData.array(r, "players");
        JSONObject winner = players.optJSONObject(((Number) w).intValue());
        if (winner != null) {
          if ("asnat".equals(winner.optString("actor"))) asnatWins++; else youssefWins++;
        }
      }
    }
    int memBest = prefs.getInt("memory-best", 0);
    int quizBest = prefs.getInt("quiz-best", 0);
    int wordleWins = prefs.getInt("wordle-wins", 0);

    LinearLayout statsCard = ui.card(parent, Color.WHITE);
    statsCard.addView(ui.label("OUR SCOREBOARD & STATS"));
    LinearLayout row1 = ui.row(8);
    row1.addView(statTile(ui, String.valueOf(asnatWins), "Asnat wins"), new LinearLayout.LayoutParams(0, -2, 1));
    row1.addView(statTile(ui, String.valueOf(youssefWins), "Youssef wins"), new LinearLayout.LayoutParams(0, -2, 1));
    row1.addView(statTile(ui, String.valueOf(ties), "Ties"), new LinearLayout.LayoutParams(0, -2, 1));
    ui.add(statsCard, row1, 10);
    LinearLayout row2 = ui.row(8);
    row2.addView(statTile(ui, memBest > 0 ? memBest + "m" : "—", "Best memory"), new LinearLayout.LayoutParams(0, -2, 1));
    row2.addView(statTile(ui, quizBest > 0 ? String.valueOf(quizBest) : "—", "Best quiz"), new LinearLayout.LayoutParams(0, -2, 1));
    row2.addView(statTile(ui, String.valueOf(wordleWins), "Wordle wins"), new LinearLayout.LayoutParams(0, -2, 1));
    ui.add(statsCard, row2, 8);

    ui.add(parent, ui.title("Cozy mini-games made from us.", 20), 20);
    String[][] items = {
      {"🖼️", "Photo Memory Match", "Flip & match pairs made from our own saved album photos"},
      {"💭", "How Well Do You Know Us?", "Trivia built from our quotes, secret vocab & soundtrack"},
      {"🟩", "Wordle Duel", "Solve today’s 5-letter couple word or set a secret word"}
    };
    for (int i = 0; i < items.length; i++) {
      final int idx = i;
      LinearLayout card = ui.card(parent, Color.WHITE);
      LinearLayout row = ui.row(12);
      row.setGravity(Gravity.CENTER_VERTICAL);
      TextView icon = ui.text(items[i][0], 24, Ui.PURPLE);
      icon.setGravity(Gravity.CENTER);
      icon.setBackground(ui.shape(Ui.PALE, 14));
      row.addView(icon, new LinearLayout.LayoutParams(ui.dp(46), ui.dp(46)));
      LinearLayout copy = ui.column();
      copy.addView(ui.title(items[i][1], 16));
      ui.add(copy, ui.text(items[i][2], 12, Ui.MUTED), 3);
      row.addView(copy, new LinearLayout.LayoutParams(0, -2, 1));
      card.addView(row);
      card.setOnClickListener(v -> {
        if (idx == 0) openMemoryMatch(activity, api, prefs);
        else if (idx == 1) openKnowUsQuiz(activity, api, prefs);
        else openWordleDuel(activity, prefs);
      });
    }
  }

  private static LinearLayout statTile(Ui ui, String value, String label) {
    LinearLayout box = ui.column();
    box.setGravity(Gravity.CENTER);
    box.setPadding(ui.dp(8), ui.dp(8), ui.dp(8), ui.dp(8));
    box.setBackground(ui.shape(Ui.BG, 14));
    TextView v = ui.title(value, 16);
    v.setTextColor(Ui.PURPLE);
    v.setGravity(Gravity.CENTER);
    TextView l = ui.text(label, 10, Ui.MUTED);
    l.setGravity(Gravity.CENTER);
    box.addView(v);
    ui.add(box, l, 2);
    return box;
  }

  private static void openMemoryMatch(MainActivity activity, ApiClient api, SharedPreferences prefs) {
    Ui ui = new Ui(activity);
    Dialog dialog = ui.fullScreenDialog();
    LinearLayout outer = ui.column();
    outer.setBackgroundColor(Ui.BG);
    ui.applyWindowInsets(outer, 0, 8, 0, 0);
    LinearLayout head = ui.row(8);
    head.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(10));
    head.addView(ui.title("🖼️ Photo Memory Match", 19), new LinearLayout.LayoutParams(0, -2, 1));
    head.addView(ui.pillButton("Done", false, dialog::dismiss));
    outer.addView(head);

    LinearLayout content = ui.column();
    content.setPadding(ui.dp(18), ui.dp(8), ui.dp(18), ui.dp(24));
    TextView banner = ui.text("Pairs: 0/6 · Moves: 0", 14, Ui.PURPLE);
    Compat.font(banner, R.font.dm_sans, 700);
    content.addView(banner);
    LinearLayout gridHost = ui.column();
    ui.add(content, gridHost, 12);
    outer.addView(ui.scroll(content), new LinearLayout.LayoutParams(-1, 0, 1));

    final String[] fallback = {"♡", "✦", "🌙", "☕", "🎧", "📷"};
    ArrayList<String[]> seeds = new ArrayList<>(); // [key, imageUrlOrEmpty, symbol]
    try {
      JSONObject mem = api.cached("/memories.json", !api.connected());
      JSONArray photos = mem == null ? null : mem.optJSONArray("photos");
      if (photos != null && photos.length() >= 4) {
        ArrayList<JSONObject> list = new ArrayList<>();
        for (int i = 0; i < photos.length(); i++) { JSONObject p = photos.optJSONObject(i); if (p != null) list.add(p); }
        Collections.shuffle(list);
        for (int i = 0; i < Math.min(6, list.size()); i++) {
          JSONObject p = list.get(i);
          seeds.add(new String[] {p.optString("id", "p" + i), ApiClient.photoURL(p), fallback[i % fallback.length]});
        }
      }
    } catch (Exception ignored) {}
    if (seeds.size() < 4) {
      seeds.clear();
      for (int i = 0; i < 6; i++) seeds.add(new String[] {"i" + i, "", fallback[i]});
    }
    final int pairCount = seeds.size();
    ArrayList<String[]> deck = new ArrayList<>();
    deck.addAll(seeds);
    deck.addAll(seeds);
    Collections.shuffle(deck);
    final boolean[] open = new boolean[deck.size()];
    final boolean[] matched = new boolean[deck.size()];
    final int[] first = {-1};
    final int[] moves = {0};
    final boolean[] locked = {false};
    Handler main = new Handler(Looper.getMainLooper());
    final Runnable[] renderRef = new Runnable[1];
    renderRef[0] = () -> {
      int matchedPairs = 0;
      for (boolean m : matched) if (m) matchedPairs++;
      matchedPairs /= 2;
      banner.setText(matchedPairs == pairCount
          ? "You matched all " + pairCount + " pairs in " + moves[0] + " moves! ♡"
          : "Pairs: " + matchedPairs + "/" + pairCount + " · Moves: " + moves[0]);
      gridHost.removeAllViews();
      int cols = 3;
      for (int r = 0; r < deck.size(); r += cols) {
        LinearLayout row = ui.row(8);
        for (int c = r; c < Math.min(deck.size(), r + cols); c++) {
          final int idx = c;
          FrameLayout tile = new FrameLayout(activity);
          boolean show = open[idx] || matched[idx];
          tile.setBackground(ui.shape(show ? Color.WHITE : Ui.PALE, 16, matched[idx] ? 0xff2e746a : 0x266b5cb5));
          tile.setClipToOutline(true);
          if (show) {
            String url = deck.get(idx)[1];
            if (!url.isEmpty()) {
              ImageView iv = new ImageView(activity);
              iv.setScaleType(ImageView.ScaleType.CENTER_CROP);
              activity.feedImages().load(url, iv);
              tile.addView(iv, new FrameLayout.LayoutParams(-1, -1));
            } else {
              TextView tv = ui.text(deck.get(idx)[2], 28, Ui.INK);
              tv.setGravity(Gravity.CENTER);
              tile.addView(tv, new FrameLayout.LayoutParams(-1, -1));
            }
          } else {
            TextView back = ui.text("♡", 24, Ui.PURPLE);
            back.setGravity(Gravity.CENTER);
            tile.addView(back, new FrameLayout.LayoutParams(-1, -1));
          }
          tile.setOnClickListener(v -> {
            if (locked[0] || open[idx] || matched[idx]) return;
            Motion.haptic(v, false);
            open[idx] = true;
            if (first[0] < 0) {
              first[0] = idx;
              renderRef[0].run();
            } else {
              int a = first[0], b = idx;
              first[0] = -1;
              moves[0]++;
              if (deck.get(a)[0].equals(deck.get(b)[0])) {
                matched[a] = true; matched[b] = true;
                Motion.haptic(v, true);
                int done = 0; for (boolean m : matched) if (m) done++;
                if (done == deck.size()) {
                  int best = prefs.getInt("memory-best", 0);
                  if (best == 0 || moves[0] < best) prefs.edit().putInt("memory-best", moves[0]).apply();
                }
                renderRef[0].run();
              } else {
                locked[0] = true;
                renderRef[0].run();
                main.postDelayed(() -> {
                  open[a] = false; open[b] = false; locked[0] = false;
                  renderRef[0].run();
                }, 650);
              }
            }
          });
          row.addView(tile, new LinearLayout.LayoutParams(0, ui.dp(106), 1));
        }
        ui.add(gridHost, row, r == 0 ? 0 : 8);
      }
    };
    renderRef[0].run();
    dialog.setContentView(outer);
    dialog.show();
    outer.requestApplyInsets();
    if (dialog.getWindow() != null) dialog.getWindow().setLayout(-1, -1);
  }

  private static void openKnowUsQuiz(MainActivity activity, ApiClient api, SharedPreferences prefs) {
    Ui ui = new Ui(activity);
    ArrayList<String[]> qs = new ArrayList<>(); // [prompt, answer, choice1, choice2, choice3?]
    try {
      JSONObject mem = api.cached("/memories.json", !api.connected());
      JSONArray quotes = mem == null ? null : mem.optJSONArray("quotes");
      if (quotes != null) {
        for (int i = 0; i < quotes.length(); i++) {
          JSONObject q = quotes.optJSONObject(i);
          if (q == null) continue;
          String text = q.optString("text"), author = q.optString("author");
          if (text.length() > 10 && ("asnat".equals(author) || "youssef".equals(author))) {
            String snip = text.length() > 105 ? text.substring(0, 105) + "…" : text;
            qs.add(new String[] {"Who wrote this quote?\n“" + snip + "”", SocialFeed.nameOf(author), "Asnat", "Youssef"});
          }
        }
      }
      JSONObject journal = api.cached("/api/journal", !api.connected());
      JSONArray jokes = journal == null ? null : journal.optJSONArray("jokes");
      if (jokes != null && jokes.length() >= 3) {
        ArrayList<String> meanings = new ArrayList<>();
        for (int i = 0; i < jokes.length(); i++) {
          String m = jokes.optJSONObject(i) == null ? "" : jokes.optJSONObject(i).optString("meaning");
          if (!m.isEmpty()) meanings.add(m);
        }
        for (int i = 0; i < Math.min(4, jokes.length()); i++) {
          JSONObject j = jokes.optJSONObject(i);
          if (j == null) continue;
          String t = j.optString("title"), m = j.optString("meaning");
          if (t.isEmpty() || m.isEmpty()) continue;
          ArrayList<String> opts = new ArrayList<>(); opts.add(m);
          for (String other : meanings) if (!other.equals(m) && opts.size() < 3) opts.add(other);
          if (opts.size() >= 2) {
            Collections.shuffle(opts);
            String[] row = new String[2 + opts.size()];
            row[0] = "What does our secret phrase “" + t + "” mean?"; row[1] = m;
            for (int k = 0; k < opts.size(); k++) row[2 + k] = opts.get(k);
            qs.add(row);
          }
        }
      }
    } catch (Exception ignored) {}
    if (qs.isEmpty()) {
      qs.add(new String[] {"When did our little story officially begin?", "October 16", "October 16", "September 16", "November 16"});
      qs.add(new String[] {"When is Asnat’s birthday?", "August 5", "August 5", "January 25", "May 8"});
      qs.add(new String[] {"When is Youssef’s birthday?", "January 25", "January 25", "August 5", "December 12"});
    }
    Collections.shuffle(qs);
    if (qs.size() > 6) qs = new ArrayList<>(qs.subList(0, 6));

    Dialog dialog = ui.fullScreenDialog();
    LinearLayout outer = ui.column();
    outer.setBackgroundColor(Ui.BG);
    ui.applyWindowInsets(outer, 0, 8, 0, 0);
    LinearLayout head = ui.row(8);
    head.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(10));
    head.addView(ui.title("💭 How Well Do You Know Us?", 19), new LinearLayout.LayoutParams(0, -2, 1));
    head.addView(ui.pillButton("Done", false, dialog::dismiss));
    outer.addView(head);

    LinearLayout body = ui.column();
    body.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(24));
    outer.addView(ui.scroll(body), new LinearLayout.LayoutParams(-1, 0, 1));

    final ArrayList<String[]> quiz = qs;
    final int[] idx = {0}, score = {0};
    final Runnable[] renderRef = new Runnable[1];
    renderRef[0] = () -> {
      body.removeAllViews();
      if (idx[0] >= quiz.size()) {
        LinearLayout done = ui.card(body, Color.WHITE);
        done.addView(ui.title("Final Score: " + score[0] + " / " + quiz.size() + " ♡", 22));
        ui.add(done, ui.text(score[0] == quiz.size() ? "Soulmates confirmed!" : "Play again to beat your best!", 14, Ui.MUTED), 8);
        ui.add(done, ui.button("Close", true, dialog::dismiss), 14);
        return;
      }
      String[] q = quiz.get(idx[0]);
      body.addView(ui.label("QUESTION " + (idx[0] + 1) + " OF " + quiz.size() + " · SCORE " + score[0]));
      LinearLayout qCard = ui.card(body, Color.WHITE);
      qCard.addView(ui.title(q[0], 17));
      for (int c = 2; c < q.length; c++) {
        final String choice = q[c];
        Button btn = ui.button(choice, false, () -> {
          boolean ok = choice.equals(q[1]);
          if (ok) {
            score[0]++;
            if (score[0] > prefs.getInt("quiz-best", 0)) prefs.edit().putInt("quiz-best", score[0]).apply();
          }
          Toast.makeText(activity, ok ? "Correct! ♡" : "Answer: " + q[1], Toast.LENGTH_SHORT).show();
          idx[0]++;
          renderRef[0].run();
        });
        ui.add(body, btn, 10);
      }
    };
    renderRef[0].run();
    dialog.setContentView(outer);
    dialog.show();
    outer.requestApplyInsets();
    if (dialog.getWindow() != null) dialog.getWindow().setLayout(-1, -1);
  }

  private static void openWordleDuel(MainActivity activity, SharedPreferences prefs) {
    Ui ui = new Ui(activity);
    Dialog dialog = ui.fullScreenDialog();
    LinearLayout outer = ui.column();
    outer.setBackgroundColor(Ui.BG);
    ui.applyWindowInsets(outer, 0, 8, 0, 0);
    LinearLayout head = ui.row(8);
    head.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(10));
    head.addView(ui.title("🟩 Wordle Duel", 19), new LinearLayout.LayoutParams(0, -2, 1));
    head.addView(ui.pillButton("Done", false, dialog::dismiss));
    outer.addView(head);

    LinearLayout body = ui.column();
    body.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(24));
    String day = HeartCounts.day(System.currentTimeMillis());
    final String[] target = {COUPLE_WORDS[Math.abs(day.hashCode()) % COUPLE_WORDS.length]};
    final ArrayList<String> guesses = new ArrayList<>();
    TextView status = ui.text("Guess today’s 5-letter couple word!", 14, Ui.PURPLE);
    Compat.font(status, R.font.dm_sans, 700);
    body.addView(status);
    LinearLayout gridHost = ui.column();
    ui.add(body, gridHost, 12);
    EditText guessIn = ui.input("5-letter guess", "", 5, false);
    guessIn.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS);
    LinearLayout controls = ui.row(8);
    controls.addView(guessIn, new LinearLayout.LayoutParams(0, -2, 1));
    Button goBtn = ui.button("Guess", true, null);
    controls.addView(goBtn);
    ui.add(body, controls, 14);
    Button secretBtn = ui.button("Set secret word for partner", false, () -> {
      EditText sec = ui.input("5-letter secret word", "", 5, false);
      sec.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD);
      new AlertDialog.Builder(activity)
          .setTitle("Set a 5-letter secret word")
          .setView(sec)
          .setNegativeButton("Cancel", null)
          .setPositiveButton("Start", (d, w) -> {
            String clean = sec.getText().toString().toUpperCase(Locale.US).replaceAll("[^A-Z]", "");
            if (clean.length() == 5) {
              target[0] = clean;
              guesses.clear();
              status.setText("Pass the phone to guess your secret word!");
              goBtn.setEnabled(true);
              renderWordleGrid(activity, ui, gridHost, guesses, target[0]);
            }
          })
          .show();
    });
    ui.add(body, secretBtn, 10);
    outer.addView(ui.scroll(body), new LinearLayout.LayoutParams(-1, 0, 1));

    goBtn.setOnClickListener(v -> {
      String clean = guessIn.getText().toString().toUpperCase(Locale.US).replaceAll("[^A-Z]", "");
      if (clean.length() != 5) { status.setText("Enter a 5-letter word."); return; }
      guesses.add(clean);
      guessIn.setText("");
      renderWordleGrid(activity, ui, gridHost, guesses, target[0]);
      if (clean.equals(target[0])) {
        prefs.edit().putInt("wordle-wins", prefs.getInt("wordle-wins", 0) + 1).apply();
        status.setText("You got it in " + guesses.size() + "/6! ♡");
        goBtn.setEnabled(false);
        Motion.haptic(v, true);
      } else if (guesses.size() >= 6) {
        status.setText("The word was " + target[0] + " ♡");
        goBtn.setEnabled(false);
      } else {
        status.setText((6 - guesses.size()) + " tries left");
      }
    });
    renderWordleGrid(activity, ui, gridHost, guesses, target[0]);
    dialog.setContentView(outer);
    dialog.show();
    outer.requestApplyInsets();
    if (dialog.getWindow() != null) dialog.getWindow().setLayout(-1, -1);
  }

  private static void renderWordleGrid(Activity activity, Ui ui, LinearLayout host, List<String> guesses, String target) {
    host.removeAllViews();
    for (int r = 0; r < 6; r++) {
      LinearLayout row = ui.row(6);
      String word = r < guesses.size() ? guesses.get(r) : "";
      for (int c = 0; c < 5; c++) {
        String ch = c < word.length() ? String.valueOf(word.charAt(c)) : "";
        int bg = Color.WHITE;
        int fg = Ui.INK;
        if (!word.isEmpty()) {
          fg = Color.WHITE;
          if (word.charAt(c) == target.charAt(c)) bg = 0xff2e746a;
          else if (target.indexOf(word.charAt(c)) >= 0) bg = 0xffd99326;
          else bg = 0xff8a94ad;
        }
        TextView cell = ui.title(ch, 20);
        cell.setTextColor(fg);
        cell.setGravity(Gravity.CENTER);
        cell.setBackground(ui.shape(bg, 12, 0x226b5cb5));
        row.addView(cell, new LinearLayout.LayoutParams(0, ui.dp(48), 1));
      }
      ui.add(host, row, r == 0 ? 0 : 6);
    }
  }
}
