package app.asechka.android;

import android.Manifest;
import android.app.*;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.media.*;
import android.os.*;
import android.util.Base64;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;

/** Short (15-60s) encrypted private voice notes inside our Love Jar. */
final class VoiceNotesDialog {
  private static final int MAX_SEC = 60;
  private static final int MAX_BYTES = 300_000;

  static void show(Activity activity, ApiClient api, String actor, Runnable onChanged) {
    Ui ui = new Ui(activity);
    Handler main = new Handler(Looper.getMainLooper());
    ExecutorService work = Executors.newSingleThreadExecutor();
    Dialog dialog = ui.fullScreenDialog();
    LinearLayout outer = ui.column();
    outer.setBackgroundColor(Ui.BG);
    ui.applyWindowInsets(outer, 0, 8, 0, 0);

    LinearLayout header = ui.row(8);
    header.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(10));
    LinearLayout titleCol = ui.column();
    titleCol.addView(ui.label("PRIVATE AUDIO"));
    ui.add(titleCol, ui.title("Our Voice Notes", 20), 2);
    header.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1));
    header.addView(ui.pillButton("Done", false, dialog::dismiss));
    outer.addView(header);

    LinearLayout box = ui.column();
    box.setPadding(ui.dp(20), ui.dp(6), ui.dp(20), ui.dp(28));

    LinearLayout recCard = ui.card(box, Color.WHITE);
    ((LinearLayout.LayoutParams) recCard.getLayoutParams()).topMargin = 0;
    LinearLayout recHead = ui.row(8);
    recHead.addView(ui.label("RECORD VOICE NOTE (UP TO 60S)"), new LinearLayout.LayoutParams(0, -2, 1));
    TextView timerText = ui.text("0:00 / 1:00", 12, Ui.MUTED);
    recHead.addView(timerText);
    recCard.addView(recHead);

    EditText captionInput = ui.input("Optional title (e.g. Goodnight message)…", "", 120, false);
    ui.add(recCard, captionInput, 10);

    TextView statusText = ui.text("Encrypted & synced privately for " + SocialFeed.nameOf("asnat".equals(actor) ? "youssef" : "asnat") + ".", 12, Ui.MUTED);
    Button recBtn = ui.button("● Record voice note", true, null);
    ui.add(recCard, recBtn, 10);
    ui.add(recCard, statusText, 8);

    LinearLayout listSlot = ui.column();
    ui.add(box, listSlot, 14);
    outer.addView(ui.scroll(box), new LinearLayout.LayoutParams(-1, 0, 1));

    final MediaRecorder[] recorder = {null};
    final File[] recordFile = {null};
    final long[] recordStart = {0};
    final MediaPlayer[] player = {null};
    final String[] playingId = {null};
    final Runnable[] stopPlaybackRef = new Runnable[1];
    final Runnable[] loadListRef = new Runnable[1];
    final Runnable[] tickRef = new Runnable[1];
    final Runnable[] stopAndSendRef = new Runnable[1];

    stopPlaybackRef[0] = () -> {
      if (player[0] != null) {
        try { player[0].stop(); } catch (Exception ignored) {}
        try { player[0].release(); } catch (Exception ignored) {}
        player[0] = null;
      }
      playingId[0] = null;
    };

    stopAndSendRef[0] = () -> {
      main.removeCallbacks(tickRef[0]);
      if (recorder[0] == null) return;
      try { recorder[0].stop(); } catch (Exception ignored) {}
      try { recorder[0].release(); } catch (Exception ignored) {}
      recorder[0] = null;
      recBtn.setText("● Record voice note");
      int sec = (int) Math.max(1, Math.min(MAX_SEC, Math.round((System.currentTimeMillis() - recordStart[0]) / 1000.0)));
      File file = recordFile[0];
      recordFile[0] = null;
      if (file == null || !file.exists() || file.length() < 64) {
        statusText.setText("Recording was too short — try again.");
        if (file != null) file.delete();
        return;
      }
      if (file.length() > MAX_BYTES) {
        statusText.setText("Voice note exceeded 300 KB — try a slightly shorter clip.");
        file.delete();
        return;
      }
      String caption = captionInput.getText().toString().trim();
      recBtn.setEnabled(false);
      statusText.setText("Encrypting & saving voice note…");
      work.execute(() -> {
        try {
          byte[] bytes = readBytes(file);
          file.delete();
          String dataUrl = "data:audio/mp4;base64," + Base64.encodeToString(bytes, Base64.NO_WRAP);
          api.post("/api/together", OfflineStore.json(
              "action", "sendVoiceNote",
              "actor", actor,
              "caption", caption,
              "durationSec", sec,
              "audio", dataUrl,
              "operationId", UUID.randomUUID().toString()));
          main.post(() -> {
            captionInput.setText("");
            timerText.setText("0:00 / 1:00");
            recBtn.setEnabled(true);
            statusText.setText("Voice note sent ♡");
            Motion.haptic(recBtn, true);
            if (onChanged != null) onChanged.run();
            loadListRef[0].run();
          });
        } catch (Exception err) {
          if (file.exists()) file.delete();
          main.post(() -> {
            recBtn.setEnabled(true);
            statusText.setText(err.getMessage() != null ? err.getMessage() : "Could not save voice note.");
          });
        }
      });
    };

    tickRef[0] = () -> {
      if (recorder[0] == null) return;
      int sec = (int) Math.min(MAX_SEC, (System.currentTimeMillis() - recordStart[0]) / 1000L);
      timerText.setText(String.format(Locale.US, "%d:%02d / 1:00", sec / 60, sec % 60));
      if (sec >= MAX_SEC) {
        stopAndSendRef[0].run();
      } else {
        main.postDelayed(tickRef[0], 250);
      }
    };

    recBtn.setOnClickListener(v -> {
      if (recorder[0] != null) {
        stopAndSendRef[0].run();
        return;
      }
      if (Build.VERSION.SDK_INT >= 23 && activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
        activity.requestPermissions(new String[] {Manifest.permission.RECORD_AUDIO}, 4092);
        statusText.setText("Grant microphone permission, then tap Record again.");
        return;
      }
      stopPlaybackRef[0].run();
      try {
        File out = new File(activity.getCacheDir(), "voice-" + UUID.randomUUID() + ".m4a");
        MediaRecorder mr = new MediaRecorder();
        mr.setAudioSource(MediaRecorder.AudioSource.MIC);
        mr.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4);
        mr.setAudioEncoder(MediaRecorder.AudioEncoder.AAC);
        mr.setAudioSamplingRate(16000);
        mr.setAudioEncodingBitRate(24000);
        mr.setAudioChannels(1);
        mr.setOutputFile(out.getAbsolutePath());
        mr.prepare();
        mr.start();
        recorder[0] = mr;
        recordFile[0] = out;
        recordStart[0] = System.currentTimeMillis();
        recBtn.setText("■ Stop & send voice note");
        statusText.setText("Recording…");
        main.post(tickRef[0]);
      } catch (Exception err) {
        statusText.setText("Couldn’t start recording: " + err.getMessage());
      }
    });

    loadListRef[0] = () -> work.execute(() -> {
      JSONArray notes = new JSONArray();
      try {
        JSONObject data = api.cached("/api/together", !api.connected());
        if (data != null && data.optJSONArray("voiceNotes") != null) notes = data.optJSONArray("voiceNotes");
      } catch (Exception ignored) {}
      final JSONArray finalNotes = notes;
      main.post(() -> {
        if (!dialog.isShowing()) return;
        listSlot.removeAllViews();
        if (finalNotes.length() == 0) {
          listSlot.addView(ui.text("No voice notes yet — record your first one above! ♡", 14, Ui.MUTED));
          return;
        }
        for (int i = finalNotes.length() - 1; i >= 0; i--) {
          JSONObject v = finalNotes.optJSONObject(i);
          if (v == null) continue;
          final String id = v.optString("id");
          final String from = v.optString("from");
          final String to = v.optString("to");
          final int dur = v.optInt("durationSec", 1);
          final String cap = v.optString("caption", "");
          JSONObject listenedBy = v.optJSONObject("listenedBy");
          boolean listened = listenedBy != null && !listenedBy.optString(to, "").isEmpty();
          boolean isPlaying = id.equals(playingId[0]);

          LinearLayout card = ui.card(listSlot, Color.WHITE);
          LinearLayout top = ui.row(8);
          top.addView(ui.text("🎙️ " + SocialFeed.nameOf(from) + " → " + SocialFeed.nameOf(to) + " · " + dur + "s", 12, Ui.PURPLE), new LinearLayout.LayoutParams(0, -2, 1));
          top.addView(ui.text(listened ? "Listened ♡" : (actor.equals(to) ? "New ✨" : "Sent"), 11, Ui.MUTED));
          card.addView(top);
          if (!cap.isEmpty()) ui.add(card, ui.text(cap, 15, Ui.INK), 6);
          LinearLayout acts = ui.row(8);
          Button playBtn = ui.pillButton(isPlaying ? "■ Stop" : "▶ Play", isPlaying, () -> {
            if (id.equals(playingId[0])) {
              stopPlaybackRef[0].run();
              loadListRef[0].run();
              return;
            }
            stopPlaybackRef[0].run();
            statusText.setText("Loading voice note…");
            work.execute(() -> {
              try {
                byte[] audioBytes = api.voiceAudio(id);
                File tmp = new File(activity.getCacheDir(), "play-" + id + ".m4a");
                try (FileOutputStream fos = new FileOutputStream(tmp)) { fos.write(audioBytes); }
                if (actor.equals(to) && !listened) {
                  try {
                    api.post("/api/together", OfflineStore.json(
                        "action", "markVoiceNoteListened",
                        "actor", actor,
                        "id", id,
                        "operationId", UUID.randomUUID().toString()));
                  } catch (Exception ignored) {}
                }
                main.post(() -> {
                  try {
                    MediaPlayer mp = new MediaPlayer();
                    mp.setDataSource(tmp.getAbsolutePath());
                    mp.prepare();
                    mp.setOnCompletionListener(m -> {
                      stopPlaybackRef[0].run();
                      tmp.delete();
                      loadListRef[0].run();
                    });
                    mp.start();
                    player[0] = mp;
                    playingId[0] = id;
                    statusText.setText("");
                    loadListRef[0].run();
                  } catch (Exception err) {
                    statusText.setText("Couldn’t play voice note.");
                  }
                });
              } catch (Exception err) {
                main.post(() -> statusText.setText(err.getMessage() != null ? err.getMessage() : "Couldn’t load voice note."));
              }
            });
          });
          Button rmBtn = ui.textButton("Remove", () -> work.execute(() -> {
            try {
              api.post("/api/together", OfflineStore.json(
                  "action", "removeVoiceNote",
                  "actor", actor,
                  "id", id,
                  "operationId", UUID.randomUUID().toString()));
              main.post(() -> {
                if (onChanged != null) onChanged.run();
                loadListRef[0].run();
              });
            } catch (Exception ignored) {}
          }));
          acts.addView(playBtn);
          acts.addView(new View(activity), new LinearLayout.LayoutParams(0, 1, 1));
          acts.addView(rmBtn);
          ui.add(card, acts, 10);
        }
      });
    });

    dialog.setOnDismissListener(d -> {
      main.removeCallbacks(tickRef[0]);
      if (recorder[0] != null) {
        try { recorder[0].stop(); } catch (Exception ignored) {}
        try { recorder[0].release(); } catch (Exception ignored) {}
        recorder[0] = null;
      }
      if (recordFile[0] != null) recordFile[0].delete();
      stopPlaybackRef[0].run();
      work.shutdown();
    });

    dialog.setContentView(outer);
    dialog.show();
    outer.requestApplyInsets();
    if (dialog.getWindow() != null) dialog.getWindow().setLayout(-1, -1);
    loadListRef[0].run();
  }

  private static byte[] readBytes(File file) throws IOException {
    try (InputStream in = new FileInputStream(file); ByteArrayOutputStream out = new ByteArrayOutputStream()) {
      byte[] buf = new byte[8192];
      int n;
      while ((n = in.read(buf)) != -1) out.write(buf, 0, n);
      return out.toByteArray();
    }
  }
}
