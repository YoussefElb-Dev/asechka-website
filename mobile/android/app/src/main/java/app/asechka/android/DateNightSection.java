package app.asechka.android;

import android.app.*;
import android.graphics.Color;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;

/** Shared Date Night & Watchlist + Spinner with dual 1-5 star ratings for Our Days tab. */
final class DateNightSection {
  private static final String[][] CATEGORIES = {
    {"all", "All"},
    {"movie", "🎬 Movie"},
    {"show", "📺 Show"},
    {"date", "🌙 Date"},
    {"food", "🍜 Food"},
    {"cozy", "🕯 Cozy"}
  };

  private String selectedCategory = "all";
  private final ExecutorService work = Executors.newSingleThreadExecutor();
  private final Handler main = new Handler(Looper.getMainLooper());

  private static String catLabel(String key) {
    for (String[] c : CATEGORIES) if (c[0].equals(key)) return c[1];
    return key;
  }

  void render(Activity activity, Ui u, LinearLayout parent, ApiClient api, JSONObject together, String actor, boolean writable, Runnable onMutated) {
    LinearLayout header = u.row(8);
    header.setTag("date-night-heading");
    LinearLayout titles = u.column();
    titles.addView(u.label("DATE NIGHT & WATCHLIST"));
    u.add(titles, u.title("Tonight’s spinner & list", 20), 2);
    header.addView(titles, new LinearLayout.LayoutParams(0, -2, 1));
    Button spinBtn = u.pillButton("🎲 Spin", true, () -> {
      String category = selectedCategory;
      work.execute(() -> {
        try {
          api.post("/api/together", OfflineStore.json(
              "action", "pickDateIdea",
              "actor", actor,
              "category", category,
              "operationId", UUID.randomUUID().toString()));
          main.post(() -> {
            Motion.haptic(parent, true);
            onMutated.run();
          });
        } catch (Exception err) {
          main.post(() -> Toast.makeText(activity, err.getMessage(), Toast.LENGTH_SHORT).show());
        }
      });
    });
    Button addBtn = u.pillButton("＋ Idea", false, () -> openEditor(activity, u, api, actor, null, onMutated));
    addBtn.setEnabled(writable);
    header.addView(spinBtn);
    header.addView(addBtn);
    u.add(parent, header, 22);

    JSONObject spin = together == null ? null : together.optJSONObject("dateSpin");
    if (spin != null && !spin.optString("title").isEmpty()) {
      LinearLayout banner = u.card(parent, Ui.PALE);
      banner.setBackground(u.shape(Ui.PALE, 18, 0x266b5cb5));
      banner.addView(u.label("🎲 TONIGHT’S SPIN · BY " + SocialFeed.nameOf(spin.optString("pickedBy")).toUpperCase(Locale.US)));
      u.add(banner, u.title(catLabel(spin.optString("category")) + " — “" + spin.optString("title") + "”", 16), 4);
      if (!spin.optString("note").isEmpty()) u.add(banner, u.text(spin.optString("note"), 13, Ui.MUTED), 4);
    }

    HorizontalScrollView filterScroll = new HorizontalScrollView(activity);
    filterScroll.setHorizontalScrollBarEnabled(false);
    LinearLayout filterRow = u.row(6);
    filterScroll.addView(filterRow);
    u.add(parent, filterScroll, 12);
    LinearLayout list = u.column();
    u.add(parent, list, 0);
    JSONArray raw = together == null ? null : together.optJSONArray("dateIdeas");
    // Filtering cached ideas is local. Keep the chip strip and its scroll position intact.
    Runnable update = () -> {
      for (int i = 0; i < CATEGORIES.length; i++) {
        TextView chip = (TextView) filterRow.getChildAt(i);
        boolean active = selectedCategory.equals(CATEGORIES[i][0]);
        chip.setSelected(active);
        chip.setTextColor(active ? Color.WHITE : Ui.INK);
        Compat.font(chip, R.font.dm_sans, active ? 700 : 500);
        chip.setBackground(u.shape(active ? Ui.PURPLE : Color.WHITE, 100, 0x226b5cb5));
      }
      list.removeAllViews();
      renderIdeas(activity, u, list, api, raw, actor, writable, onMutated, spinBtn);
    };
    for (String[] cat : CATEGORIES) {
      TextView chip = u.text(cat[1], 12, Ui.INK);
      chip.setPadding(u.dp(12), u.dp(6), u.dp(12), u.dp(6));
      chip.setMinimumHeight(u.dp(48));
      chip.setGravity(Gravity.CENTER);
      chip.setOnClickListener(v -> {
        if (selectedCategory.equals(cat[0])) return;
        selectedCategory = cat[0];
        update.run();
      });
      filterRow.addView(chip);
    }
    update.run();
  }

  private void renderIdeas(Activity activity, Ui u, LinearLayout parent, ApiClient api, JSONArray raw,
      String actor, boolean writable, Runnable onMutated, Button spinBtn) {
    ArrayList<JSONObject> items = new ArrayList<>();
    if (raw != null) {
      for (int i = 0; i < raw.length(); i++) {
        JSONObject item = raw.optJSONObject(i);
        if (item == null) continue;
        if ("all".equals(selectedCategory) || selectedCategory.equals(item.optString("category"))) items.add(item);
      }
    }
    Collections.sort(items, (a, b) -> Boolean.compare(a.optBoolean("done"), b.optBoolean("done")));
    boolean hasOpenIdea = false;
    for (JSONObject candidate : items) if (!candidate.optBoolean("done")) { hasOpenIdea = true; break; }
    spinBtn.setEnabled(writable && hasOpenIdea);
    spinBtn.setContentDescription(hasOpenIdea ? "Spin for tonight" : "Add an unfinished idea to spin");
    if (items.isEmpty()) {
      LinearLayout emptyCard = u.card(parent, Color.WHITE);
      emptyCard.addView(u.text("Add movies, shows, food spots, or cozy date nights and tap Spin for tonight! ♡", 13, Ui.MUTED));
      return;
    }
    for (final JSONObject item : items) {
      boolean done = item.optBoolean("done");
      LinearLayout card = u.card(parent, Color.WHITE);
      LinearLayout top = u.row(8);
      LinearLayout left = u.column();
      left.addView(u.text(catLabel(item.optString("category")) + " · " + (done ? "Done ♡" : "Up next"), 11, Ui.PURPLE));
      u.add(left, u.title(item.optString("title"), 16), 3);
      top.addView(left, new LinearLayout.LayoutParams(0, -2, 1));
      ImageView more = Glyph.view(activity, "more", Ui.PURPLE);
      more.setPadding(u.dp(8), u.dp(8), u.dp(8), u.dp(8));
      more.setContentDescription("Options for " + item.optString("title"));
      more.setEnabled(writable);
      more.setOnClickListener(v -> {
        if (!writable) return;
        Ui.Sheet menu = u.sheet("Date night idea", item.optString("title"));
        menu.item(done ? "Move to up next" : "Mark done & rate ★", "", "check.circle", false, () -> save(activity, api, actor, item.optString("id"), item.optString("title"), item.optString("category"), item.optString("note"), !done, null, onMutated));
        menu.item("Edit", "", "words", false, () -> openEditor(activity, u, api, actor, item, onMutated));
        menu.item("Remove", "", "close", true, () -> remove(activity, api, actor, item.optString("id"), onMutated));
        menu.show();
      });
      top.addView(more, new LinearLayout.LayoutParams(u.dp(48), u.dp(48)));
      card.addView(top);
      if (!item.optString("note").isEmpty()) u.add(card, u.text(item.optString("note"), 14, Ui.MUTED), 6);
      if (done) {
        JSONObject ratings = item.optJSONObject("ratings");
        for (final String who : new String[] {"asnat", "youssef"}) {
          int cur = ratings == null ? 0 : ratings.optInt(who, 0);
          TextView whoLabel = u.text(SocialFeed.nameOf(who) + " · " + (cur > 0 ? cur + "/5" : "Not rated"), 13, Ui.MUTED);
          u.add(card, whoLabel, 8);
          if (!who.equals(actor)) continue;
          LinearLayout starRow = u.row(0);
          starRow.setGravity(Gravity.CENTER_VERTICAL);
          for (int s = 1; s <= 5; s++) {
            final int star = s;
            TextView st = u.text("★", 18, star <= cur ? 0xffe08b2c : 0xffcfd4e6);
            st.setMinimumHeight(u.dp(48));
            st.setGravity(Gravity.CENTER);
            st.setContentDescription("Rate " + item.optString("title") + " " + star + " out of 5");
            st.setSelected(star == cur);
            st.setEnabled(writable);
            if (writable) {
              st.setOnClickListener(v -> {
                try {
                  JSONObject r = new JSONObject().put(who, star);
                  save(activity, api, who, item.optString("id"), item.optString("title"), item.optString("category"), item.optString("note"), true, r, onMutated);
                } catch (Exception ignored) {}
              });
            }
            starRow.addView(st, new LinearLayout.LayoutParams(0, -2, 1f));
          }
          u.add(card, starRow, 6);
        }
      }
    }
  }

  private void openEditor(Activity activity, Ui u, ApiClient api, String actor, JSONObject original, Runnable onMutated) {
    LinearLayout box = u.column();
    box.setPadding(u.dp(20), u.dp(10), u.dp(20), u.dp(6));
    EditText titleIn = u.input("e.g. Studio Ghibli marathon, ramen spot…", original == null ? "" : original.optString("title"), 120, false);
    String[] catIds = {"movie", "show", "date", "food", "cozy"};
    String[] catLabels = {"Movie", "Show", "Date", "Food", "Cozy"};
    int initialCat = 2;
    String category = original == null ? selectedCategory : original.optString("category");
    for (int i = 0; i < catIds.length; i++) if (catIds[i].equals(category)) initialCat = i;
    Spinner catSpin = u.spinner(catLabels, initialCat, Color.WHITE, 0x226b5cb5);
    EditText noteIn = u.input("Optional note or vibe…", original == null ? "" : original.optString("note"), 400, true);
    CheckBox doneBox = new CheckBox(activity);
    doneBox.setText("We already did this");
    doneBox.setTextColor(Ui.INK);
    doneBox.setChecked(original != null && original.optBoolean("done"));
    box.addView(titleIn);
    u.add(box, catSpin, 10);
    u.add(box, noteIn, 10);
    u.add(box, doneBox, 8);
    AlertDialog dialog = new AlertDialog.Builder(activity)
        .setTitle(original == null ? "Add date or watch idea" : "Edit date idea")
        .setView(box)
        .setNegativeButton("Cancel", null)
        .setPositiveButton("Save ♡", null)
        .show();
    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
      String title = titleIn.getText().toString().trim();
      if (title.isEmpty()) {
        titleIn.setError("Give your idea a title.");
        titleIn.requestFocus();
        return;
      }
      save(activity, api, actor, original == null ? null : original.optString("id"), title,
          catIds[catSpin.getSelectedItemPosition()], noteIn.getText().toString().trim(), doneBox.isChecked(), null, onMutated);
      dialog.dismiss();
    });
  }

  private void save(Activity activity, ApiClient api, String actor, String id, String title, String category, String note, boolean done, JSONObject ratings, Runnable onMutated) {
    work.execute(() -> {
      try {
        JSONObject payload = OfflineStore.json(
            "action", "saveDateIdea",
            "actor", actor,
            "title", title,
            "category", category,
            "note", note,
            "done", done,
            "operationId", UUID.randomUUID().toString());
        if (id != null && !id.isEmpty()) payload.put("id", id);
        if (ratings != null) payload.put("ratings", ratings);
        api.post("/api/together", payload);
        main.post(onMutated);
      } catch (Exception err) {
        main.post(() -> Toast.makeText(activity, err.getMessage(), Toast.LENGTH_SHORT).show());
      }
    });
  }

  private void remove(Activity activity, ApiClient api, String actor, String id, Runnable onMutated) {
    work.execute(() -> {
      try {
        api.post("/api/together", OfflineStore.json(
            "action", "removeDateIdea",
            "actor", actor,
            "id", id,
            "operationId", UUID.randomUUID().toString()));
        main.post(onMutated);
      } catch (Exception err) {
        main.post(() -> Toast.makeText(activity, err.getMessage(), Toast.LENGTH_SHORT).show());
      }
    });
  }

  void close() {
    work.shutdown();
  }
}
