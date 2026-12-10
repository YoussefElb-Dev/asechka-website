package app.asechka.android;

import android.app.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;

/** Our Love Jar & read-once secret notes, with durable offline receipts and pinning. */
final class Messages {
  interface Actor {
    String get();
  }

  interface Visible {
    boolean getAsBoolean();
  }

  private final Activity activity;
  private final ApiClient api;
  private final Actor actor;
  private final Visible visible;
  private final Ui ui;
  private final Handler main = new Handler(Looper.getMainLooper());
  private final ExecutorService worker = Executors.newSingleThreadExecutor();
  private Dialog incoming;
  private String showing = "";
  private boolean checking;

  Messages(Activity activity, ApiClient api, Actor actor, Visible visible) {
    this.activity = activity;
    this.api = api;
    this.actor = actor;
    this.visible = visible;
    ui = new Ui(activity);
  }

  static String preview(String text) {
    String clean = text.trim().replaceAll("\\s+", " ");
    int count = clean.codePointCount(0, clean.length());
    return count > 60 ? clean.substring(0, clean.offsetByCodePoints(0, 60)) + "…" : clean;
  }

  static void project(JSONObject data, JSONObject body, long at) throws Exception {
    JSONArray list = data.optJSONArray("messages");
    if (list == null) {
      list = new JSONArray();
      data.put("messages", list);
    }
    String action = body.optString("action"), id = body.optString("operationId");
    if (action.equals("sendMessage")) {
      for (int i = 0; i < list.length(); i++)
        if (id.equals(list.getJSONObject(i).optString("id"))) return;
      String who = body.optString("actor"), text = body.optString("text");
      String mode = body.optString("mode", "once");
      boolean pinned = mode.equals("jar") && body.optBoolean("pinned", false);
      if (pinned) {
        for (int i = 0; i < list.length(); i++) list.getJSONObject(i).put("pinned", false);
      }
      JSONObject note = OfflineStore.json(
          "id", id,
          "from", who,
          "to", who.equals("asnat") ? "youssef" : "asnat",
          "text", text,
          "preview", preview(text),
          "mode", mode,
          "pinned", pinned,
          "createdAt", Dates.timestamp(at),
          "day", HeartCounts.day(at),
          "closedAt", JSONObject.NULL,
          "pending", true);
      list.put(note);
      if (pinned) data.put("pinnedNote", note);
    } else if (action.equals("pinMessage")) {
      String targetId = body.optString("id");
      boolean pinned = body.optBoolean("pinned", true);
      JSONObject latestPinned = null;
      for (int i = 0; i < list.length(); i++) {
        JSONObject item = list.getJSONObject(i);
        if (item.optString("id").equals(targetId)) {
          item.put("pinned", pinned);
        } else if (pinned) {
          item.put("pinned", false);
        }
        if (item.optBoolean("pinned") && "jar".equals(item.optString("mode"))) latestPinned = item;
      }
      data.put("pinnedNote", latestPinned == null ? JSONObject.NULL : latestPinned);
    } else {
      for (int i = 0; i < list.length(); i++) {
        JSONObject item = list.getJSONObject(i);
        if (item.optString("id").equals(body.optString("id"))) {
          if (!"jar".equals(item.optString("mode"))) item.remove("text");
          item.put("closedAt", Dates.timestamp(at));
        }
      }
    }
  }

  private JSONArray list() throws Exception {
    JSONObject data = api.cached("/api/together", !api.connected());
    return data == null || data.optJSONArray("messages") == null
        ? new JSONArray()
        : data.optJSONArray("messages");
  }

  private JSONObject dismissed() {
    JSONObject data = api.store.read("closed-messages");
    return data == null ? new JSONObject() : data;
  }

  void suspend() {
    if (incoming != null) {
      incoming.dismiss();
      incoming = null;
      showing = "";
    }
  }

  void close() {
    suspend();
    worker.shutdown();
  }

  void check() {
    if (checking || incoming != null || !visible.getAsBoolean()) return;
    checking = true;
    String who = actor.get();
    worker.execute(
        () -> {
          JSONObject candidate = null;
          try {
            JSONArray items = list();
            JSONObject closed = dismissed();
            for (int i = 0; i < items.length(); i++) {
              JSONObject m = items.getJSONObject(i);
              if (who.equals(m.optString("to"))
                  && m.isNull("closedAt")
                  && !closed.has(m.optString("id"))
                  && m.has("text")) {
                candidate = OfflineStore.copy(m);
                break;
              }
            }
          } catch (Exception ignored) {
          }
          JSONObject result = candidate;
          main.post(
              () -> {
                checking = false;
                if (result != null
                    && incoming == null
                    && visible.getAsBoolean()
                    && who.equals(actor.get())) show(result);
              });
        });
  }

  private void show(JSONObject message) {
    incoming = new Dialog(activity);
    incoming.setCancelable(false);
    showing = message.optString("id");
    boolean isJar = "jar".equals(message.optString("mode"));
    LinearLayout box = ui.column();
    box.setPadding(ui.dp(24), ui.dp(26), ui.dp(24), ui.dp(24));
    box.setBackground(ui.shape(Ui.BG, 28));
    TextView icon = ui.text("♡", 42, Ui.PURPLE);
    icon.setGravity(Gravity.CENTER);
    box.addView(icon);
    ui.add(box, ui.title(isJar ? "A new Love Jar note" : "A little message for you", 23), 12);
    ui.add(
        box,
        ui.text(
            "From " + SocialFeed.nameOf(message.optString("from")) + (isJar ? " · saved in our Love Jar" : " · just this once"),
            13,
            Ui.MUTED),
        8);
    TextView text = ui.text(message.optString("text"), 20, Ui.INK);
    text.setTextIsSelectable(isJar);
    text.setLineSpacing(ui.dp(5), 1);
    LinearLayout textBox = ui.column();
    textBox.addView(text);
    ScrollView scroll = ui.scroll(textBox);
    LinearLayout.LayoutParams body = new LinearLayout.LayoutParams(-1, 0, 1);
    body.topMargin = ui.dp(22);
    box.addView(scroll, body);
    ui.add(
        box,
        ui.text(
            isJar
                ? "This note stays safe in our Love Jar and on Home."
                : "Closing keeps only a short note in history. The full message won’t open again.",
            12,
            Ui.MUTED),
        20);
    Button close = ui.button(isJar ? "Keep in our Love Jar ♡" : "Keep it in my heart ♡", true, null);
    close.setOnClickListener(
        v -> {
          close.setEnabled(false);
          String id = showing;
          worker.execute(
              () -> {
                try {
                  api.store.enqueue(
                      "/api/together",
                      OfflineStore.json(
                          "action", "closeMessage",
                          "id", id,
                          "actor", actor.get(),
                          "operationId", UUID.randomUUID().toString()));
                  JSONObject closed = dismissed();
                  closed.put(id, true);
                  api.store.write("closed-messages", closed);
                  main.post(
                      () -> {
                        if (incoming != null) incoming.dismiss();
                        incoming = null;
                        showing = "";
                        Motion.haptic(close, true);
                        check();
                      });
                  api.syncPending();
                } catch (Exception e) {
                  main.post(
                      () -> {
                        close.setEnabled(true);
                        Toast.makeText(activity, "Couldn’t save closing yet. Try again.", Toast.LENGTH_LONG).show();
                      });
                }
              });
        });
    ui.add(box, close, 18);
    incoming.setContentView(box);
    incoming.show();
    incoming.getWindow().setBackgroundDrawableResource(android.R.color.transparent);
    incoming
        .getWindow()
        .setLayout(
            Math.min(ui.dp(440), activity.getResources().getDisplayMetrics().widthPixels - ui.dp(32)),
            Math.min(ui.dp(680), activity.getResources().getDisplayMetrics().heightPixels - ui.dp(80)));
    Motion.enter(box, 1);
  }

  void open() {
    Ui.Sheet sheet =
        ui.sheet("Our Love Jar", "Three warm notes each, every day · pin your favorite to Home.");
    sheet.item(
        "Drop a note in our Love Jar",
        "Keep & pin on Home, or send a read-once secret for " + SocialFeed.nameOf(actor.get().equals("asnat") ? "youssef" : "asnat"),
        "♡",
        false,
        this::compose);
    sheet.item(
        "Love Jar & note history",
        "Read saved Love Jar notes & pin to Home",
        "≡",
        false,
        this::history);
    sheet.item(
        "Voice notes (up to 60s)",
        "Record & play private encrypted voice notes",
        "🎙",
        false,
        () -> VoiceNotesDialog.show(activity, api, actor.get(), () -> {
          if (activity instanceof MainActivity) ((MainActivity) activity).refreshHomeExtras();
        }));
    sheet.item("Our home-screen widgets", "Six little windows into us", "✦", false, this::widgets);
    sheet.show();
  }

  void compose() {
    Dialog dialog = new Dialog(activity);
    dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
    LinearLayout box = ui.column();
    box.setPadding(ui.dp(22), ui.dp(20), ui.dp(22), ui.dp(22));
    box.setBackground(ui.shape(Ui.BG, 28, 0x266b5cb5));
    LinearLayout header = ui.row(8);
    LinearLayout titleCol = ui.column();
    titleCol.addView(ui.label("LITTLE MESSAGE"));
    ui.add(
        titleCol,
        ui.title(
            "Just for " + SocialFeed.nameOf(actor.get().equals("asnat") ? "youssef" : "asnat"),
            22),
        2);
    header.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1));
    header.addView(ui.pillButton("Back", false, dialog::dismiss));
    box.addView(header);
    TextView note = ui.text("3 per day · keep in our Love Jar or send read-once", 12, Ui.MUTED);
    ui.add(box, note, 8);
    final boolean[] keepInJar = {true};
    LinearLayout seg = ui.row(6);
    seg.setPadding(ui.dp(4), ui.dp(4), ui.dp(4), ui.dp(4));
    seg.setBackground(ui.shape(Ui.PALE, 18, 0x166b5cb5));
    Button jarMode = ui.button("Love Jar (keep)", true, null);
    Button onceMode = ui.button("Read once", false, null);
    Button send = ui.button("Drop in our Love Jar ♡", true, null);
    Runnable updateMode =
        () -> {
          for (int i = 0; i < 2; i++) {
            Button b = i == 0 ? jarMode : onceMode;
            boolean active = (i == 0) == keepInJar[0];
            b.setTextSize(13);
            b.setMinHeight(ui.dp(36));
            b.setMinimumHeight(ui.dp(36));
            b.setPadding(ui.dp(10), ui.dp(6), ui.dp(10), ui.dp(6));
            b.setBackground(
                ui.shape(
                    active ? Ui.PRIMARY : android.graphics.Color.TRANSPARENT,
                    14,
                    active ? Ui.PRIMARY : android.graphics.Color.TRANSPARENT));
            b.setTextColor(active ? android.graphics.Color.WHITE : Ui.PURPLE);
          }
          send.setText(keepInJar[0] ? "Drop in our Love Jar ♡" : "Send read-once secret");
        };
    jarMode.setOnClickListener(
        v -> {
          keepInJar[0] = true;
          updateMode.run();
        });
    onceMode.setOnClickListener(
        v -> {
          keepInJar[0] = false;
          updateMode.run();
        });
    seg.addView(jarMode, new LinearLayout.LayoutParams(0, -2, 1));
    seg.addView(onceMode, new LinearLayout.LayoutParams(0, -2, 1));
    updateMode.run();
    ui.add(box, seg, 12);
    EditText text = ui.input("Something only you could say…", "", 1000, true);
    HorizontalScrollView presetScroll = new HorizontalScrollView(activity);
    presetScroll.setHorizontalScrollBarEnabled(false);
    LinearLayout presetRow = ui.row(6);
    for (final String preset : new String[] {
      "Thinking of you right now ♡",
      "So proud of you always ✨",
      "Miss you so much 🥺",
      "Goodnight my love 🌙"
    }) {
      TextView chip = ui.text(preset, 11, Ui.INK);
      chip.setPadding(ui.dp(10), ui.dp(6), ui.dp(10), ui.dp(6));
      chip.setBackground(ui.shape(android.graphics.Color.WHITE, 100, 0x246b5cb5));
      chip.setOnClickListener(v -> { text.setText(preset); text.setSelection(preset.length()); });
      presetRow.addView(chip);
    }
    presetScroll.addView(presetRow);
    ui.add(box, presetScroll, 10);
    text.setMinLines(4);
    text.setMaxLines(8);
    text.setBackground(ui.shape(android.graphics.Color.WHITE, 18, 0x1e6b5cb5));
    text.setPadding(ui.dp(16), ui.dp(14), ui.dp(16), ui.dp(14));
    JSONObject draft = api.store.read("message-draft:" + actor.get());
    if (draft != null) text.setText(draft.optString("text"));
    ui.add(box, text, 14);
    LinearLayout metaRow = ui.row(8);
    TextView feedback = ui.text("", 12, Ui.PURPLE);
    metaRow.addView(feedback, new LinearLayout.LayoutParams(0, -2, 1));
    TextView counter = ui.text(text.getText().length() + " / 1,000", 11, Ui.MUTED);
    metaRow.addView(counter);
    text.addTextChangedListener(
        new TextWatcher() {
          public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
          public void onTextChanged(CharSequence s, int start, int before, int count) {
            counter.setText(s.length() + " / 1,000");
          }
          public void afterTextChanged(Editable s) {}
        });
    ui.add(box, metaRow, 8);
    send.setOnClickListener(
        v -> {
          String content = text.getText().toString().trim();
          if (content.isEmpty()) {
            feedback.setText("Write your little note first.");
            return;
          }
          boolean jar = keepInJar[0];
          send.setEnabled(false);
          worker.execute(
              () -> {
                try {
                  JSONArray items = list();
                  String today = HeartCounts.day(System.currentTimeMillis());
                  int used = 0;
                  for (int i = 0; i < items.length(); i++) {
                    JSONObject m = items.getJSONObject(i);
                    if (m.optString("from").equals(actor.get()) && today.equals(m.optString("day")))
                      used++;
                  }
                  if (used >= 3)
                    throw new Exception("All three are sent for today. More at midnight Eastern. ♡");
                  api.post(
                      "/api/together",
                      OfflineStore.json(
                          "action", "sendMessage",
                          "actor", actor.get(),
                          "text", content,
                          "mode", jar ? "jar" : "once",
                          "pinned", jar,
                          "operationId", UUID.randomUUID().toString()));
                  api.store.remove("message-draft:" + actor.get());
                  main.post(
                      () -> {
                        text.setText("");
                        dialog.dismiss();
                        Motion.haptic(send, true);
                        Toast.makeText(
                                activity,
                                api.connected()
                                    ? (jar ? "Saved & pinned in our Love Jar ♡" : "Secret message sent ♡")
                                    : "Saved · sends when you reconnect",
                                Toast.LENGTH_LONG)
                            .show();
                        if (activity instanceof MainActivity) ((MainActivity) activity).refreshHomeExtras();
                      });
                } catch (Exception e) {
                  main.post(
                      () -> {
                        send.setEnabled(true);
                        feedback.setText(e.getMessage());
                      });
                }
              });
        });
    ui.add(box, send, 14);
    dialog.setOnDismissListener(
        d -> {
          String saved = text.getText().toString();
          worker.execute(
              () -> {
                try {
                  api.store.write("message-draft:" + actor.get(), OfflineStore.json("text", saved));
                } catch (Exception ignored) {
                }
              });
        });
    dialog.setContentView(box);
    dialog.show();
    if (dialog.getWindow() != null) {
      dialog.getWindow().setBackgroundDrawableResource(android.R.color.transparent);
      dialog
          .getWindow()
          .setLayout(
              Math.min(activity.getResources().getDisplayMetrics().widthPixels - ui.dp(28), ui.dp(500)),
              -2);
    }
  }

  void widgets() {
    Dialog dialog = ui.fullScreenDialog();
    LinearLayout outer = ui.column();
    outer.setBackgroundColor(Ui.BG);
    ui.applyWindowInsets(outer, 0, 8, 0, 0);
    LinearLayout header = ui.row(8);
    header.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(10));
    LinearLayout titleCol = ui.column();
    titleCol.addView(ui.label("HOME SCREEN STUDIO"));
    ui.add(titleCol, ui.title("Our home-screen widgets", 20), 2);
    header.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1));
    header.addView(ui.pillButton("Done", false, dialog::dismiss));
    outer.addView(header);

    LinearLayout box = ui.column();
    box.setPadding(ui.dp(20), ui.dp(6), ui.dp(20), ui.dp(28));
    LinearLayout bgStudioSlot = ui.column();
    box.addView(bgStudioSlot);
    LinearLayout infoCard = ui.card(box, android.graphics.Color.WHITE);
    infoCard.addView(ui.label("HOW TO ADD"));
    ui.add(
        infoCard,
        ui.text(
            "Long-press your Home Screen, choose Widgets, then find Asechka. “Our time together” shows all your time milestones plus selected mood.",
            13,
            Ui.MUTED),
        6);
    LinearLayout previewsSlot = ui.column();
    box.addView(previewsSlot);
    outer.addView(ui.scroll(box), new LinearLayout.LayoutParams(-1, 0, 1));
    dialog.setContentView(outer);
    dialog.show();
    outer.requestApplyInsets();
    dialog.getWindow().setLayout(-1, -1);

    final Runnable[] reloadRef = new Runnable[1];
    reloadRef[0] =
        () -> {
          if (!dialog.isShowing()) return;
          bgStudioSlot.removeAllViews();
          LinearLayout bgCard = ui.card(bgStudioSlot, android.graphics.Color.WHITE);
          ((LinearLayout.LayoutParams) bgCard.getLayoutParams()).topMargin = 0;
          boolean hasAll = UniverseWidgets.hasExactBackground(activity, -1);
          boolean hasAny = UniverseWidgets.hasAnyBackground(activity);
          LinearLayout bgTop = ui.row(12);
          bgTop.setGravity(Gravity.CENTER_VERTICAL);
          android.graphics.Bitmap thumb = UniverseWidgets.loadThumbnail(activity, -1);
          if (thumb != null) {
            ImageView previewThumb = new ImageView(activity);
            previewThumb.setImageBitmap(thumb);
            previewThumb.setScaleType(ImageView.ScaleType.CENTER_CROP);
            previewThumb.setBackground(ui.shape(Ui.PALE, 14));
            previewThumb.setClipToOutline(true);
            bgTop.addView(previewThumb, new LinearLayout.LayoutParams(ui.dp(48), ui.dp(48)));
          } else {
            TextView iconBox = ui.text("🖼", 20, Ui.PURPLE);
            iconBox.setGravity(Gravity.CENTER);
            iconBox.setBackground(ui.shape(Ui.PALE, 14));
            bgTop.addView(iconBox, new LinearLayout.LayoutParams(ui.dp(48), ui.dp(48)));
          }
          LinearLayout bgCopy = ui.column();
          bgCopy.addView(ui.label("WIDGET BACKGROUND STUDIO"));
          ui.add(
              bgCopy,
              ui.title(hasAll ? "Custom photo active" : "Add, resize & position a photo", 15),
              2);
          ui.add(
              bgCopy,
              ui.text("Pick one photo for all widgets, or customize any widget below.", 12, Ui.MUTED),
              2);
          bgTop.addView(bgCopy, new LinearLayout.LayoutParams(0, -2, 1));
          bgCard.addView(bgTop);

          LinearLayout bgActions = ui.row(6);
          Button pickAll =
              ui.button(
                  hasAll ? "Change photo" : "Choose photo",
                  true,
                  () -> {
                    if (activity instanceof MainActivity) {
                      ((MainActivity) activity)
                          .pickWidgetBackground(
                              -1,
                              () -> {
                                reloadRef[0].run();
                                openWidgetPhotoEditor(-1, reloadRef[0]);
                              });
                    }
                  });
          bgActions.addView(pickAll, new LinearLayout.LayoutParams(0, ui.dp(42), 1));
          if (hasAll) {
            Button resizeAll =
                ui.pillButton(
                    "Resize",
                    false,
                    () -> openWidgetPhotoEditor(-1, reloadRef[0]));
            bgActions.addView(resizeAll, new LinearLayout.LayoutParams(-2, ui.dp(42)));
            Button clearAll =
                ui.pillButton(
                    "Remove",
                    false,
                    () -> {
                      UniverseWidgets.clearBackground(activity, -1);
                      Toast.makeText(activity, "Restored signature gradient backdrop ♡", Toast.LENGTH_SHORT)
                          .show();
                      reloadRef[0].run();
                    });
            bgActions.addView(clearAll, new LinearLayout.LayoutParams(-2, ui.dp(42)));
          }
          ui.add(bgCard, bgActions, 12);

          if (hasAny) {
            ui.add(bgCard, ui.label("PHOTO OVERLAY TINT"), 12);
            LinearLayout dimRow = ui.row(6);
            int currentDim = UniverseWidgets.getDimMode(activity);
            String[] dimLabels = {"Soft", "Balanced", "Deep"};
            for (int m = 0; m < dimLabels.length; m++) {
              final int mode = m;
              Button b = ui.pillButton(dimLabels[m], currentDim == mode, () -> {
                UniverseWidgets.setDimMode(activity, mode);
                reloadRef[0].run();
              });
              b.setTextSize(12);
              b.setMinHeight(ui.dp(34));
              b.setMinimumHeight(ui.dp(34));
              dimRow.addView(b, new LinearLayout.LayoutParams(0, ui.dp(34), 1));
            }
            ui.add(bgCard, dimRow, 6);
          }

          worker.execute(
              () -> {
                try {
                  java.util.List<RemoteViews> previews = UniverseWidgets.previews(activity, api);
                  main.post(
                      () -> {
                        if (!dialog.isShowing()) return;
                        previewsSlot.removeAllViews();
                        String partner = "asnat".equals(actor.get()) ? "Youssef" : "Asnat";
                        for (int i = 0; i < previews.size(); i++) {
                          final int kind = i;
                          LinearLayout rowHead = ui.row(6);
                          rowHead.setGravity(Gravity.CENTER_VERTICAL);
                          LinearLayout rowTitle = ui.column();
                          TextView name =
                              ui.text(
                                  kind < UniverseWidgets.TITLES.length ? UniverseWidgets.TITLES[kind] : "Widget",
                                  13,
                                  Ui.INK);
                          Compat.font(name, R.font.dm_sans, 700);
                          rowTitle.addView(name);
                          String subCopy = null;
                          if (kind == 4) subCopy = "All time milestones + " + partner + "’s mood";
                          else if (kind == 6) subCopy = partner + "’s Missing you / Sending a kiss status";
                          else if (kind == 7) subCopy = "Pinned Love Jar note on Home";
                          else if (kind == 8) subCopy = "Shared Song of the Moment";
                          else if (kind == 9) subCopy = "Next monthiversary, anniversary & milestone";
                          if (subCopy != null) {
                            TextView sub = ui.text(subCopy, 11, Ui.PURPLE);
                            Compat.font(sub, R.font.dm_sans, 600);
                            rowTitle.addView(sub);
                          }
                          rowHead.addView(rowTitle, new LinearLayout.LayoutParams(0, -2, 1));
                          boolean hasOwn = UniverseWidgets.hasExactBackground(activity, kind);
                          Button photoBtn =
                              ui.pillButton(
                                  hasOwn ? "Change" : "+ Photo",
                                  hasOwn,
                                  () -> {
                                    if (activity instanceof MainActivity) {
                                      ((MainActivity) activity)
                                          .pickWidgetBackground(
                                              kind,
                                              () -> {
                                                reloadRef[0].run();
                                                openWidgetPhotoEditor(kind, reloadRef[0]);
                                              });
                                    }
                                  });
                          photoBtn.setTextSize(11);
                          photoBtn.setMinHeight(ui.dp(30));
                          photoBtn.setMinimumHeight(ui.dp(30));
                          photoBtn.setPadding(ui.dp(10), ui.dp(4), ui.dp(10), ui.dp(4));
                          rowHead.addView(photoBtn);
                          if (hasOwn) {
                            Button resizeBtn =
                                ui.pillButton(
                                    "Position",
                                    false,
                                    () -> openWidgetPhotoEditor(kind, reloadRef[0]));
                            resizeBtn.setTextSize(11);
                            resizeBtn.setMinHeight(ui.dp(30));
                            resizeBtn.setMinimumHeight(ui.dp(30));
                            resizeBtn.setPadding(ui.dp(9), ui.dp(4), ui.dp(9), ui.dp(4));
                            rowHead.addView(resizeBtn);
                            Button resetBtn =
                                ui.pillButton(
                                    "Reset",
                                    false,
                                    () -> {
                                      UniverseWidgets.clearBackground(activity, kind);
                                      reloadRef[0].run();
                                    });
                            resetBtn.setTextSize(11);
                            resetBtn.setMinHeight(ui.dp(30));
                            resetBtn.setMinimumHeight(ui.dp(30));
                            resetBtn.setPadding(ui.dp(9), ui.dp(4), ui.dp(9), ui.dp(4));
                            rowHead.addView(resetBtn);
                          }
                          ui.add(previewsSlot, rowHead, 16);
                          View card = previews.get(i).apply(activity, previewsSlot);
                          LinearLayout.LayoutParams p =
                              new LinearLayout.LayoutParams(-1, ui.dp(kind == 4 || kind == 9 ? 182 : 164));
                          p.topMargin = ui.dp(6);
                          previewsSlot.addView(card, p);
                        }
                      });
                } catch (Exception ignored) {
                }
              });
        };
    reloadRef[0].run();
  }

  private void openWidgetPhotoEditor(int targetKind, Runnable onSaved) {
    final android.graphics.Bitmap src = UniverseWidgets.loadExactSourceBitmap(activity, targetKind);
    if (src == null) return;
    Dialog editor = ui.fullScreenDialog();
    LinearLayout outer = ui.column();
    outer.setBackgroundColor(Ui.BG);
    ui.applyWindowInsets(outer, 0, 8, 0, 0);
    LinearLayout header = ui.row(8);
    header.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(10));
    LinearLayout titleCol = ui.column();
    titleCol.addView(ui.label("RESIZE & POSITION"));
    String heading =
        targetKind >= 0 && targetKind < UniverseWidgets.TITLES.length
            ? UniverseWidgets.TITLES[targetKind]
            : "All widgets background";
    ui.add(titleCol, ui.title(heading, 19), 2);
    header.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1));
    header.addView(ui.pillButton("Cancel", false, editor::dismiss));
    outer.addView(header);

    LinearLayout box = ui.column();
    box.setPadding(ui.dp(20), ui.dp(6), ui.dp(20), ui.dp(28));
    ui.add(
        box,
        ui.text(
            "Drag directly on the widget preview to move your photo, pinch or drag the sliders to zoom and frame it.",
            13,
            Ui.MUTED),
        0);

    final float[] state = UniverseWidgets.getExactFrame(activity, targetKind); // [scale, ox, oy]
    final int[] dimState = {UniverseWidgets.getDimMode(activity)};
    final android.graphics.Bitmap[] currentBmp = {null};

    ImageView preview = new ImageView(activity);
    preview.setScaleType(ImageView.ScaleType.FIT_XY);
    LinearLayout.LayoutParams prevParams = new LinearLayout.LayoutParams(-1, ui.dp(178));
    prevParams.topMargin = ui.dp(14);
    box.addView(preview, prevParams);

    LinearLayout controlsCard = ui.card(box, android.graphics.Color.WHITE);
    TextView zoomLabel = ui.label("ZOOM · 1.00x");
    controlsCard.addView(zoomLabel);
    SeekBar zoomBar = new SeekBar(activity);
    zoomBar.setMax(200);
    zoomBar.setProgress(Math.round((state[0] - 1f) * 100f));
    ui.add(controlsCard, zoomBar, 4);

    TextView horizLabel = ui.label("HORIZONTAL POSITION · 0%");
    ui.add(controlsCard, horizLabel, 10);
    SeekBar horizBar = new SeekBar(activity);
    horizBar.setMax(200);
    horizBar.setProgress(Math.round((state[1] + 1f) * 100f));
    ui.add(controlsCard, horizBar, 4);

    TextView vertLabel = ui.label("VERTICAL POSITION · 0%");
    ui.add(controlsCard, vertLabel, 10);
    SeekBar vertBar = new SeekBar(activity);
    vertBar.setMax(200);
    vertBar.setProgress(Math.round((state[2] + 1f) * 100f));
    ui.add(controlsCard, vertBar, 4);

    final Runnable renderPreview =
        () -> {
          zoomLabel.setText(String.format(Locale.US, "ZOOM · %.2fx", state[0]));
          horizLabel.setText(String.format(Locale.US, "HORIZONTAL POSITION · %d%%", Math.round(state[1] * 100f)));
          vertLabel.setText(String.format(Locale.US, "VERTICAL POSITION · %d%%", Math.round(state[2] * 100f)));
          android.graphics.Bitmap next =
              UniverseWidgets.renderFramedBitmap(src, 560, 280, 42f, state[0], state[1], state[2], dimState[0]);
          if (next != null) {
            android.graphics.Bitmap old = currentBmp[0];
            currentBmp[0] = next;
            preview.setImageBitmap(next);
            if (old != null && !old.isRecycled()) old.recycle();
          }
        };

    SeekBar.OnSeekBarChangeListener sliderListener =
        new SeekBar.OnSeekBarChangeListener() {
          @Override
          public void onProgressChanged(SeekBar bar, int p, boolean fromUser) {
            if (!fromUser) return;
            if (bar == zoomBar) state[0] = 1f + p / 100f;
            else if (bar == horizBar) state[1] = (p - 100f) / 100f;
            else if (bar == vertBar) state[2] = (p - 100f) / 100f;
            renderPreview.run();
          }
          @Override public void onStartTrackingTouch(SeekBar b) {}
          @Override public void onStopTrackingTouch(SeekBar b) {}
        };
    zoomBar.setOnSeekBarChangeListener(sliderListener);
    horizBar.setOnSeekBarChangeListener(sliderListener);
    vertBar.setOnSeekBarChangeListener(sliderListener);

    ScaleGestureDetector scaleDetector =
        new ScaleGestureDetector(
            activity,
            new ScaleGestureDetector.SimpleOnScaleGestureListener() {
              @Override
              public boolean onScale(ScaleGestureDetector d) {
                state[0] = Math.max(1f, Math.min(3f, state[0] * d.getScaleFactor()));
                zoomBar.setProgress(Math.round((state[0] - 1f) * 100f));
                renderPreview.run();
                return true;
              }
            });
    final float[] lastTouch = {0f, 0f};
    final boolean[] dragging = {false};
    preview.setOnTouchListener(
        (v, ev) -> {
          scaleDetector.onTouchEvent(ev);
          if (v.getParent() != null) v.getParent().requestDisallowInterceptTouchEvent(true);
          if (ev.getActionMasked() == MotionEvent.ACTION_DOWN) {
            lastTouch[0] = ev.getX();
            lastTouch[1] = ev.getY();
            dragging[0] = true;
          } else if (ev.getActionMasked() == MotionEvent.ACTION_MOVE && dragging[0] && !scaleDetector.isInProgress()) {
            float dx = (ev.getX() - lastTouch[0]) / Math.max(1f, v.getWidth() * 0.45f);
            float dy = (ev.getY() - lastTouch[1]) / Math.max(1f, v.getHeight() * 0.45f);
            lastTouch[0] = ev.getX();
            lastTouch[1] = ev.getY();
            state[1] = Math.max(-1f, Math.min(1f, state[1] + dx));
            state[2] = Math.max(-1f, Math.min(1f, state[2] + dy));
            horizBar.setProgress(Math.round((state[1] + 1f) * 100f));
            vertBar.setProgress(Math.round((state[2] + 1f) * 100f));
            renderPreview.run();
          } else if (ev.getActionMasked() == MotionEvent.ACTION_UP || ev.getActionMasked() == MotionEvent.ACTION_CANCEL) {
            dragging[0] = false;
          }
          return true;
        });

    ui.add(controlsCard, ui.label("PHOTO OVERLAY TINT"), 12);
    LinearLayout tintRow = ui.row(6);
    String[] dimLabels = {"Soft", "Balanced", "Deep"};
    Button[] tintButtons = new Button[3];
    final Runnable[] refreshTintButtons = new Runnable[1];
    refreshTintButtons[0] =
        () -> {
          for (int m = 0; m < 3; m++) {
            boolean active = dimState[0] == m;
            tintButtons[m].setBackground(ui.shape(active ? Ui.PURPLE : Ui.PALE, 20));
            tintButtons[m].setTextColor(active ? android.graphics.Color.WHITE : Ui.PURPLE);
          }
        };
    for (int m = 0; m < 3; m++) {
      final int mode = m;
      Button b = ui.pillButton(dimLabels[m], dimState[0] == mode, () -> {
        dimState[0] = mode;
        refreshTintButtons[0].run();
        renderPreview.run();
      });
      b.setTextSize(12);
      b.setMinHeight(ui.dp(34));
      b.setMinimumHeight(ui.dp(34));
      tintButtons[m] = b;
      tintRow.addView(b, new LinearLayout.LayoutParams(0, ui.dp(34), 1));
    }
    ui.add(controlsCard, tintRow, 6);

    LinearLayout footerRow = ui.row(8);
    Button resetBtn =
        ui.button(
            "Center & Reset",
            false,
            () -> {
              state[0] = 1f;
              state[1] = 0f;
              state[2] = 0f;
              zoomBar.setProgress(0);
              horizBar.setProgress(100);
              vertBar.setProgress(100);
              renderPreview.run();
            });
    Button saveBtn =
        ui.button(
            "Save framing ♡",
            true,
            () -> {
              UniverseWidgets.setDimMode(activity, dimState[0]);
              UniverseWidgets.setFrame(activity, targetKind, state[0], state[1], state[2]);
              Toast.makeText(activity, "Saved photo position & zoom ♡", Toast.LENGTH_SHORT).show();
              editor.dismiss();
              if (onSaved != null) onSaved.run();
            });
    footerRow.addView(resetBtn, new LinearLayout.LayoutParams(0, ui.dp(44), 1));
    footerRow.addView(saveBtn, new LinearLayout.LayoutParams(0, ui.dp(44), 1));
    ui.add(controlsCard, footerRow, 16);

    outer.addView(ui.scroll(box), new LinearLayout.LayoutParams(-1, 0, 1));
    editor.setContentView(outer);
    editor.setOnDismissListener(
        d -> {
          if (currentBmp[0] != null && !currentBmp[0].isRecycled()) currentBmp[0].recycle();
          if (!src.isRecycled()) src.recycle();
        });
    renderPreview.run();
    editor.show();
    outer.requestApplyInsets();
    editor.getWindow().setLayout(-1, -1);
  }

  void history() {
    worker.execute(
        () -> {
          try {
            JSONArray items = list();
            String who = actor.get();
            main.post(
                () -> {
                  Dialog dialog = ui.fullScreenDialog();
                  LinearLayout outer = ui.column();
                  outer.setBackgroundColor(Ui.BG);
                  ui.applyWindowInsets(outer, 0, 8, 0, 0);
                  LinearLayout header = ui.row(8);
                  header.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(10));
                  LinearLayout titleCol = ui.column();
                  titleCol.addView(ui.label("SAVED NOTES & SECRETS"));
                  ui.add(titleCol, ui.title("Our Love Jar & history", 20), 2);
                  header.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1));
                  header.addView(
                      ui.pillButton(
                          "＋ Note",
                          true,
                          () -> {
                            dialog.dismiss();
                            compose();
                          }));
                  header.addView(ui.pillButton("Done", false, dialog::dismiss));
                  outer.addView(header);
                  LinearLayout box = ui.column();
                  box.setPadding(ui.dp(20), ui.dp(4), ui.dp(20), ui.dp(28));
                  ui.add(
                      box,
                      ui.text(
                          "Love Jar notes stay readable forever and can be pinned on Home. Read-once secrets keep only a short preview.",
                          13,
                          Ui.MUTED),
                      4);
                  for (int i = items.length() - 1; i >= 0; i--) {
                    JSONObject m = items.optJSONObject(i);
                    if (m == null
                        || !who.equals(m.optString("from")) && !who.equals(m.optString("to")))
                      continue;
                    boolean isJar = "jar".equals(m.optString("mode"));
                    boolean isPinned = m.optBoolean("pinned", false);
                    LinearLayout card = ui.column();
                    card.setPadding(ui.dp(18), ui.dp(16), ui.dp(18), ui.dp(16));
                    card.setBackground(
                        ui.shape(
                            isPinned ? Ui.PALE : 0xffffffff,
                            22,
                            isPinned ? 0x336b5cb5 : 0x1a6b5cb5));
                    LinearLayout meta = ui.row(8);
                    meta.addView(
                        ui.text(
                            (who.equals(m.optString("from"))
                                    ? "To " + SocialFeed.nameOf(m.optString("to"))
                                    : "From " + SocialFeed.nameOf(m.optString("from")))
                                + " · "
                                + m.optString("day")
                                + (isPinned ? " · Pinned ♡" : ""),
                            12,
                            Ui.PURPLE),
                        new LinearLayout.LayoutParams(0, -2, 1));
                    if (isJar) {
                      String noteId = m.optString("id");
                      Button pinBtn =
                          ui.pillButton(
                              isPinned ? "Unpin from Home" : "Pin to Home ♡",
                              isPinned,
                              () -> {
                                worker.execute(
                                    () -> {
                                      try {
                                        api.post(
                                            "/api/together",
                                            OfflineStore.json(
                                                "action",
                                                "pinMessage",
                                                "actor",
                                                who,
                                                "id",
                                                noteId,
                                                "pinned",
                                                !isPinned,
                                                "operationId",
                                                UUID.randomUUID().toString()));
                                        main.post(
                                            () -> {
                                              dialog.dismiss();
                                              if (activity instanceof MainActivity)
                                                ((MainActivity) activity).refreshHomeExtras();
                                              history();
                                            });
                                      } catch (Exception ignored) {
                                      }
                                    });
                              });
                      pinBtn.setTextSize(12);
                      pinBtn.setMinHeight(ui.dp(30));
                      pinBtn.setMinimumHeight(ui.dp(30));
                      pinBtn.setPadding(ui.dp(12), ui.dp(4), ui.dp(12), ui.dp(4));
                      meta.addView(pinBtn);
                    }
                    card.addView(meta);
                    String display =
                        isJar && !m.optString("text").isEmpty()
                            ? m.optString("text")
                            : m.optString("preview");
                    TextView bodyText = ui.text(display, 16, Ui.INK);
                    bodyText.setLineSpacing(ui.dp(3), 1f);
                    ui.add(card, bodyText, 10);
                    ui.add(
                        card,
                        ui.text(
                            isJar
                                ? "Kept in our Love Jar ♡"
                                : (m.isNull("closedAt")
                                    ? "Waiting to be received"
                                    : "Read once · kept in our hearts"),
                            11,
                            Ui.MUTED),
                        8);
                    ui.add(box, card, 12);
                  }
                  if (items.length() == 0)
                    ui.add(
                        box,
                        ui.text(
                            "Our first Love Jar note is waiting to be written. ♡", 16, Ui.MUTED),
                        24);
                  outer.addView(ui.scroll(box), new LinearLayout.LayoutParams(-1, 0, 1));
                  dialog.setContentView(outer);
                  dialog.show();
                  outer.requestApplyInsets();
                  dialog.getWindow().setLayout(-1, -1);
                });
          } catch (Exception ignored) {
          }
        });
  }
}
