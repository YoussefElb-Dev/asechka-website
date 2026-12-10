package app.asechka.android;

import android.app.*;
import android.content.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import app.asechka.android.Compat.Consumer;
import org.json.*;

/** Modularized translator results and offline translation history helpers extracted from MainActivity. */
final class TranslatorTab {
  static void openHistory(
      Activity activity,
      OfflineStore store,
      Consumer<JSONObject> onSelect,
      Consumer<String> onToast) {
    JSONObject saved = store.read("translation-history");
    JSONArray history = saved == null || saved.optJSONArray("items") == null ? new JSONArray() : saved.optJSONArray("items");
    if (history.length() == 0) {
      onToast.accept("Your translations will be saved here after you translate.");
      return;
    }
    String[] names = new String[history.length()];
    for (int i = 0; i < names.length; i++) {
      JSONObject row = history.optJSONObject(i);
      JSONObject input = row == null ? null : row.optJSONObject("input");
      names[i] = input == null ? "" : input.optString("text");
    }
    new AlertDialog.Builder(activity)
        .setTitle("Saved translations")
        .setItems(
            names,
            (d, index) -> {
              JSONObject entry = history.optJSONObject(index);
              if (entry != null) onSelect.accept(store.read("translation:" + entry.optString("id")));
            })
        .setNegativeButton("Close", null)
        .show();
  }

  static void renderResults(
      Activity activity,
      Ui u,
      LinearLayout output,
      JSONObject translations,
      String[] languageIds,
      String[] languageNames,
      Runnable renderEmpty,
      Consumer<String> onToast) {
    output.removeAllViews();
    JSONArray results = translations == null ? null : translations.optJSONArray("translations");
    if (results == null || results.length() == 0) {
      renderEmpty.run();
      return;
    }
    for (int i = 0; i < results.length(); i++) {
      JSONObject item = results.optJSONObject(i);
      if (item == null) continue;
      LinearLayout c = u.card(output, Ui.PALE);
      String lang = item.optString("language"), name = lang;
      for (int j = 0; j < languageIds.length; j++) {
        if (languageIds[j].equals(lang)) name = languageNames[j];
      }
      u.add(c, u.label(name), 0);
      TextView text = u.text(item.optString("text"), 22, Ui.INK);
      text.setTextIsSelectable(true);
      text.setTextLocale(Locale.forLanguageTag(lang));
      text.setTextDirection(
          lang.equals("ar-EG") || lang.equals("he")
              ? View.TEXT_DIRECTION_RTL
              : View.TEXT_DIRECTION_LTR);
      u.add(c, text, 16);
      u.add(
          c,
          u.button(
              "Copy translation  ↗",
              false,
              () -> {
                ClipboardManager cm = (ClipboardManager) activity.getSystemService(Context.CLIPBOARD_SERVICE);
                if (cm != null) cm.setPrimaryClip(ClipData.newPlainText("Our words", item.optString("text")));
                onToast.accept("Copied. Ready for a little message ♡");
              }),
          14);
      LinearLayout details = u.column();
      for (String[] field :
          new String[][] {
            {"pronunciation", "How it sounds"},
            {"backTranslation", "The meaning in English"},
            {"note", "A little language note"}
          }) {
        String value = item.optString(field[0]);
        if (!value.isEmpty()) {
          u.add(details, u.label(field[1]), 16);
          TextView detail = u.text(value, 14, Ui.INK);
          detail.setTextIsSelectable(true);
          u.add(details, detail, 6);
        }
      }
      details.setVisibility(View.GONE);
      u.add(
          c,
          u.button(
              "Pronunciation & meaning  ⌄",
              false,
              () -> {
                Motion.layout((ViewGroup) details.getParent());
                details.setVisibility(
                    details.getVisibility() == View.VISIBLE ? View.GONE : View.VISIBLE);
              }),
          10);
      u.add(c, details, 0);
    }
  }
}
