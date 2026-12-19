package app.asechka.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.view.View;
import android.view.ViewGroup;
import android.widget.*;
import java.util.concurrent.atomic.AtomicInteger;
import org.json.JSONObject;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowAlertDialog;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class DateNightSectionTest {
  private DateNightSection section;
  private LinearLayout page;
  private final AtomicInteger mutations = new AtomicInteger();

  @Before public void open() throws Exception {
    Activity activity = Robolectric.buildActivity(Activity.class).setup().get();
    Ui ui = new Ui(activity);
    page = ui.column();
    activity.setContentView(page);
    section = new DateNightSection();
    JSONObject data = new JSONObject("{\"dateIdeas\":["
        + "{\"category\":\"movie\",\"title\":\"Movie night\",\"done\":true},"
        + "{\"category\":\"food\",\"title\":\"Cafe\",\"done\":false}]}");
    section.render(activity, ui, page, null, data, "asnat", true, mutations::incrementAndGet);
  }

  @After public void close() { if (section != null) section.close(); }

  private static <T extends View> T find(View node, Class<T> type, String text) {
    if (type.isInstance(node) && (text == null || text.contentEquals(((TextView)node).getText())))
      return type.cast(node);
    if (node instanceof ViewGroup group) {
      for (int i = 0; i < group.getChildCount(); i++) {
        T child = find(group.getChildAt(i), type, text);
        if (child != null) return child;
      }
    }
    return null;
  }

  private TextView label(String text) { return find(page, TextView.class, text); }

  @Test public void switchingFiltersIsImmediateAndLocal() {
    assertNotNull(label("Cafe"));
    label("🎬 Movie").performClick();
    assertNull("Unrelated ideas should disappear immediately", label("Cafe"));
    assertNotNull(label("Movie night"));
    assertFalse(label("🎲 Spin").isEnabled());
    label("All").performClick();
    assertTrue(label("🎲 Spin").isEnabled());
    assertNotNull(label("Cafe"));
    assertEquals(0, mutations.get());
  }

  @Test public void newIdeaUsesActiveFilterAndBlankSavePreservesEditor() {
    label("🎬 Movie").performClick();
    label("＋ Idea").performClick();
    AlertDialog dialog = ShadowAlertDialog.getLatestAlertDialog();
    View root = dialog.getWindow().getDecorView();
    assertEquals("Movie", find(root, Spinner.class, null).getSelectedItem());
    EditText title = find(root, EditText.class, null);
    title.setText("   ");
    dialog.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
    assertTrue(dialog.isShowing());
    assertNotNull(title.getError());
    assertEquals(0, mutations.get());
    dialog.dismiss();
  }
}
