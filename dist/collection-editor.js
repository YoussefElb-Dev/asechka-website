const make = (tag, className, text) => {
  const element = document.createElement(tag);
  if (className) element.className = className;
  if (text) element.textContent = text;
  return element;
};

export function memoryPhotoURL(photo) {
  return /^[a-f0-9-]{36}$/i.test(photo.id || '') && /^assets\/photos\//.test(photo.src)
    ? `/api/together-photo?kind=memory&id=${encodeURIComponent(photo.id)}&v=${encodeURIComponent(photo.revision || photo.contentHash || photo.id)}`
    : photo.src;
}

export async function preparePhoto(file) {
  if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type)) throw new Error('Choose a JPG, PNG, or WebP picture.');
  if (file.size > 25 * 1024 * 1024) throw new Error('Choose a picture smaller than 25 MB.');
  let bitmap;
  try { bitmap = await createImageBitmap(file); }
  catch { throw new Error('This picture couldn’t be opened. Try a JPG, PNG, or WebP file.'); }
  try {
    let longest = 1600;
    while (longest >= 400) {
      const scale = Math.min(1, longest / Math.max(bitmap.width, bitmap.height));
      const canvas = document.createElement('canvas');
      canvas.width = Math.max(1, Math.round(bitmap.width * scale));
      canvas.height = Math.max(1, Math.round(bitmap.height * scale));
      const context = canvas.getContext('2d');
      context.fillStyle = '#fff'; context.fillRect(0, 0, canvas.width, canvas.height);
      context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
      for (const quality of [.86, .74, .62, .5]) {
        const data = canvas.toDataURL('image/jpeg', quality);
        if (data.length <= 420000) return data;
      }
      longest = Math.floor(longest * .7);
    }
    throw new Error('This picture is a little too detailed. Try a smaller copy.');
  } finally { bitmap.close(); }
}

export function createMemoryEditor({ onSaved, quoteList, photoGrid }) {
  let photoCollection = 'memories';
  let writable = false, loaded = false, busy = false, preparingPhoto = false, kind, editing, opener, photoData, removalOnly = false;
  let photoGen = 0, lastPayload = '', operationId;
  const toolbars = [];
  const dialog = make('dialog', 'memory-editor');
  dialog.id = 'memory-editor';
  dialog.setAttribute('aria-labelledby', 'memory-editor-title');
  dialog.innerHTML = `
    <button type="button" class="memory-editor-close" aria-label="Close editor">×</button>
    <p class="eyebrow">A LITTLE SOMETHING TO KEEP</p>
    <h2 id="memory-editor-title" class="handwritten"></h2>
    <p class="memory-editor-intro">For our collection. For both of us.</p>
    <div class="memory-remove-preview" hidden><img alt="" hidden><p dir="auto"></p></div>
    <form>
      <fieldset>
        <div class="memory-type-switch" role="group" aria-label="Post type" hidden>
          <button type="button" data-switch-kind="Photo" aria-pressed="false">Photo</button>
          <button type="button" data-switch-kind="Quote" aria-pressed="false">Quote</button>
        </div>
        <div data-fields="quote">
          <div class="memory-label-row"><label for="memory-text">The words I want to keep</label><span class="memory-char-count" data-count="text">0 / 10,000</span></div>
          <textarea id="memory-text" name="text" rows="5" maxlength="10000" placeholder="Something I wanted to tell you…" dir="auto"></textarea>
          <label for="memory-note">A little note <span>(optional)</span></label>
          <input id="memory-note" name="note" maxlength="1000" placeholder="Where we were, or why it made me think of you" dir="auto">
        </div>
        <div data-fields="photo" hidden>
          <label for="memory-file">Our picture</label>
          <div class="memory-file-box"><span class="memory-file-caption">Pick or drop a moment from your camera roll</span>
            <input id="memory-file" name="file" type="file" accept="image/jpeg,image/png,image/webp" aria-describedby="memory-file-help">
          </div>
          <p id="memory-file-help" class="memory-field-help">JPG, PNG, or WebP · up to 25 MB. We’ll resize it for you.</p>
          <div class="memory-photo-wrap" hidden>
            <img class="memory-photo-preview" alt="Preview of the picture you’re saving">
            <button type="button" class="memory-photo-remove-top" aria-label="Remove photo">×</button>
          </div>
          <button type="button" class="memory-clear-photo" hidden>× Remove photo</button>
          <div class="memory-label-row"><label for="memory-caption">A caption <span>(optional)</span></label><span class="memory-char-count" data-count="caption">0 / 1,000</span></div>
          <textarea id="memory-caption" name="caption" rows="2" maxlength="1000" placeholder="The story behind this little moment…" dir="auto"></textarea>
          <label for="memory-collection">Keep in</label>
          <select id="memory-collection" name="collection" aria-describedby="memory-collection-help">
            <option value="memories">Memories</option><option value="photography">Photography</option>
          </select>
          <p id="memory-collection-help" class="memory-field-help">Memories of us, or Photography: little things, seen by us. You can move a picture here anytime.</p>
        </div>
        <label for="memory-date">A date to remember</label>
        <input id="memory-date" name="date" type="date" required>
      </fieldset>
      <p class="memory-editor-status" role="status" aria-live="polite" hidden></p>
      <div class="memory-delete-confirm" hidden>
        <p>Remove this memory from our collection? Both of us will see the change.</p>
        <div class="memory-editor-buttons"><button type="button" class="memory-confirm-remove">Yes, remove it</button><button type="button" class="memory-keep">Keep it</button></div>
      </div>
      <div class="memory-editor-buttons memory-main-buttons">
        <button class="button button-primary memory-save" type="submit">Save to our collection ♡</button>
        <button class="memory-cancel" type="button">Cancel</button>
      </div>
      <button class="memory-remove" type="button" hidden>Remove this memory</button>
    </form>`;
  document.body.append(dialog);
  const form = dialog.querySelector('form');
  const fields = form.querySelector('fieldset');
  const close = dialog.querySelector('.memory-editor-close');
  const save = dialog.querySelector('.memory-save');
  const remove = dialog.querySelector('.memory-remove');
  const status = dialog.querySelector('.memory-editor-status');
  const previewWrap = dialog.querySelector('.memory-photo-wrap');
  const preview = dialog.querySelector('.memory-photo-preview');
  const topClearPhotoBtn = dialog.querySelector('.memory-photo-remove-top');
  const clearPhotoBtn = dialog.querySelector('.memory-clear-photo');
  const fileBox = dialog.querySelector('.memory-file-box');
  const typeSwitch = dialog.querySelector('.memory-type-switch');
  const textCount = dialog.querySelector('[data-count="text"]');
  const captionCount = dialog.querySelector('[data-count="caption"]');
  const file = form.elements.file;
  const confirmation = dialog.querySelector('.memory-delete-confirm');
  const mainButtons = dialog.querySelector('.memory-main-buttons');
  const removalPreview = dialog.querySelector('.memory-remove-preview');

  function updateCounts() {
    textCount.textContent = `${form.elements.text.value.length.toLocaleString()} / 10,000`;
    captionCount.textContent = `${form.elements.caption.value.length.toLocaleString()} / 1,000`;
  }
  form.elements.text.addEventListener('input', updateCounts);
  form.elements.caption.addEventListener('input', updateCounts);
  function message(text, error = false) {
    status.hidden = !text; status.textContent = text;
    status.classList.toggle('is-error', error);
  }
  function setBusy(value) {
    busy = value; fields.disabled = value;
    dialog.querySelectorAll('button').forEach(button => { button.disabled = value; });
    dialog.setAttribute('aria-busy', String(value));
  }
  function syncPhotoPreview() {
    const showingNew = Boolean(photoData);
    const showingOriginal = !showingNew && Boolean(editing && !removalOnly && kind === 'Photo');
    previewWrap.hidden = kind !== 'Photo' || (!showingNew && !showingOriginal);
    topClearPhotoBtn.hidden = !showingNew;
    clearPhotoBtn.hidden = kind !== 'Photo' || (!showingNew && !preparingPhoto);
    clearPhotoBtn.textContent = preparingPhoto ? '× Cancel photo' : '× Remove photo';
  }
  function confirmRemove(value) {
    confirmation.hidden = !value; mainButtons.hidden = value; remove.hidden = !editing || value;
    (value ? dialog.querySelector('.memory-keep') : save).focus();
  }
  function applyKind(nextKind) {
    kind = nextKind;
    typeSwitch.hidden = Boolean(editing || removalOnly);
    typeSwitch.querySelectorAll('[data-switch-kind]').forEach(btn => {
      btn.setAttribute('aria-pressed', String(btn.dataset.switchKind === kind));
    });
    dialog.querySelector('[data-fields="quote"]').hidden = kind !== 'Quote';
    dialog.querySelector('[data-fields="photo"]').hidden = kind !== 'Photo';
    form.elements.text.required = kind === 'Quote';
    file.required = kind === 'Photo' && !editing && !photoData;
    syncPhotoPreview();
    updateCounts();
    if (!removalOnly) {
      dialog.querySelector('#memory-editor-title').textContent = editing ? (kind === 'Quote' ? 'A little change to our words.' : 'A little change to our moment.') : (kind === 'Quote' ? 'Something I want to tell you.' : photoCollection === 'photography' ? 'A little thing you noticed.' : 'Another moment with you.');
      dialog.querySelector('.memory-editor-intro').textContent = kind === 'Photo' && form.elements.collection.value === 'photography' ? 'Little things, seen by us.' : 'For our collection. For both of us.';
    }
  }
  function clearSelectedPhoto() {
    if (busy) return;
    photoGen += 1;
    preparingPhoto = false;
    save.disabled = false;
    photoData = undefined;
    file.value = '';
    if (editing && !removalOnly) {
      preview.src = memoryPhotoURL(editing);
      message('Replacement removed — keeping the original picture.');
    } else {
      preview.removeAttribute('src');
      file.required = kind === 'Photo';
      message('Photo removed. Pick another picture or switch to Quote.');
    }
    syncPhotoPreview();
  }
  typeSwitch.querySelectorAll('[data-switch-kind]').forEach(btn => {
    btn.addEventListener('click', () => {
      if (busy || editing || removalOnly) return;
      const next = btn.dataset.switchKind;
      if (next === kind) return;
      if (next === 'Quote' && preparingPhoto) {
        photoGen += 1;
        preparingPhoto = false;
        save.disabled = false;
      }
      if (next === 'Quote' && !form.elements.text.value.trim() && form.elements.caption.value.trim()) {
        form.elements.text.value = form.elements.caption.value;
      } else if (next === 'Photo' && !form.elements.caption.value.trim() && form.elements.text.value.trim()) {
        form.elements.caption.value = form.elements.text.value;
      }
      message('');
      applyKind(next);
    });
  });
  clearPhotoBtn.addEventListener('click', clearSelectedPhoto);
  topClearPhotoBtn.addEventListener('click', clearSelectedPhoto);
  function open(nextKind, item, source, mode = 'edit') {
    if (!writable) return;
    photoGen += 1; preparingPhoto = false;
    kind = nextKind; editing = item ? { ...item } : null; opener = source;
    removalOnly = mode === 'remove';
    photoData = undefined; lastPayload = ''; operationId = undefined;
    form.reset(); message(''); preview.removeAttribute('src'); previewWrap.hidden = true; clearPhotoBtn.hidden = true;
    fields.hidden = removalOnly;
    removalPreview.hidden = !removalOnly;
    const removalImage = removalPreview.querySelector('img');
    removalImage.hidden = true; removalImage.removeAttribute('src');
    removalPreview.querySelector('p').textContent = '';
    form.elements.text.value = item?.text || '';
    form.elements.note.value = item?.note || '';
    form.elements.caption.value = item?.caption || '';
    form.elements.collection.value = item ? item.collection ?? 'memories' : photoCollection;
    applyKind(nextKind);
    const today = new Date();
    form.elements.date.value = /^\d{4}-\d{2}-\d{2}$/.test(item?.date || '') ? item.date : new Date(today.getTime() - today.getTimezoneOffset() * 60000).toISOString().slice(0, 10);
    if (removalOnly) {
      dialog.querySelector('#memory-editor-title').textContent = kind === 'Quote' ? 'Remove this quote?' : 'Remove this picture?';
      dialog.querySelector('.memory-editor-intro').textContent = 'A little pause before we let this one go.';
      removalPreview.querySelector('p').textContent = kind === 'Quote' ? item.text : item.caption || 'A moment with you';
      if (kind === 'Photo') { removalImage.src = memoryPhotoURL(item); removalImage.alt = item.alt || item.caption || 'The picture selected for removal'; removalImage.hidden = false; }
    }
    dialog.querySelector('.memory-file-caption').textContent = editing ? 'Keep this picture, or choose a replacement' : 'Pick or drop a moment from your camera roll';
    if (kind === 'Photo' && editing && !removalOnly) { preview.src = memoryPhotoURL(item); syncPhotoPreview(); }
    confirmation.hidden = true; mainButtons.hidden = false; remove.hidden = !editing;
    save.textContent = editing ? 'Save our changes ♡' : 'Save to our collection ♡';
    dialog.showModal(); document.body.classList.add('dialog-open');
    if (removalOnly) confirmRemove(true);
    else (kind === 'Quote' ? form.elements.text : editing ? form.elements.caption : file).focus();
  }

  for (const [list, type] of [[quoteList, 'Quote'], [photoGrid, 'Photo']]) {
    if (!list) continue;
    const toolbar = make('div', 'memory-toolbar');
    const button = make('button', 'button memory-add', type === 'Quote' ? '+ Add a quote' : '+ Add a picture');
    button.type = 'button'; button.disabled = true;
    button.addEventListener('click', () => open(type, null, button));
    const note = make('p', 'memory-toolbar-note', 'Connecting our collection…');
    note.setAttribute('role', 'status');
    toolbar.append(button);
    if (!document.body.classList.contains('collection-page')) {
      const manage = make('a', 'memory-manage', type === 'Quote' ? 'Edit / remove quotes ↗' : 'Edit / remove pictures ↗');
      manage.href = type === 'Quote' ? '/quotes.html' : '/pictures.html';
      toolbar.append(manage);
    }
    toolbar.append(note);
    const section = list.closest('section');
    const intro = section.querySelector('.collection-intro');
    if (intro) intro.after(toolbar);
    else (section.querySelector('.quote-carousel') || list).before(toolbar);
    toolbars.push({ button, note, type });
  }

  async function handlePickedFile(pickedFile) {
    if (!pickedFile || busy) return;
    const gen = ++photoGen;
    const previous = photoData;
    preparingPhoto = true;
    save.disabled = true;
    syncPhotoPreview();
    message('Getting your picture ready…');
    try {
      const prepared = await preparePhoto(pickedFile);
      if (gen !== photoGen) return;
      photoData = prepared;
      preview.src = photoData;
      message('Ready to keep. Add a caption if you’d like.');
    } catch (error) {
      if (gen !== photoGen) return;
      photoData = previous;
      file.value = '';
      message(error.message, true);
    } finally {
      if (gen === photoGen) {
        preparingPhoto = false;
        save.disabled = false;
        file.required = kind === 'Photo' && !editing && !photoData;
        syncPhotoPreview();
      }
    }
  }
  file.addEventListener('change', () => { if (file.files[0]) handlePickedFile(file.files[0]); });
  for (const evt of ['dragenter', 'dragover']) {
    fileBox.addEventListener(evt, event => { event.preventDefault(); fileBox.classList.add('is-dragover'); });
  }
  for (const evt of ['dragleave', 'drop']) {
    fileBox.addEventListener(evt, () => fileBox.classList.remove('is-dragover'));
  }
  fileBox.addEventListener('drop', event => {
    event.preventDefault();
    const dropped = event.dataTransfer?.files?.[0];
    if (dropped) handlePickedFile(dropped);
  });

  async function submit(action) {
    if (busy) return;
    const input = { action, ...(editing ? { id: editing.editKey, expectedVersion: editing.editVersion } : {}) };
    if (!action.startsWith('remove')) {
      if (!form.reportValidity()) return;
      input.date = form.elements.date.value;
      if (kind === 'Quote') {
        input.text = form.elements.text.value.trim(); input.note = form.elements.note.value.trim();
        if (!input.text) { message('Write a few words before saving this quote.', true); form.elements.text.focus(); return; }
      } else {
        input.caption = form.elements.caption.value.trim();
        // An unchanged selection leaves older uncategorized photos untouched and
        // lets the server preserve the category on ordinary caption/image edits.
        if (!editing || form.elements.collection.value !== (editing.collection ?? 'memories')) input.collection = form.elements.collection.value;
        if (photoData) input.photo = photoData;
        if (!editing && !photoData) { message('Choose the picture you’d like to keep.', true); return; }
      }
    }
    // Reuse the operation after a lost response, so trying again cannot add a duplicate.
    const payload = JSON.stringify(input);
    if (payload !== lastPayload) { operationId = crypto.randomUUID(); lastPayload = payload; }
    setBusy(true); message(action.startsWith('remove') ? 'Removing this memory…' : 'Saving this little memory for both of us…');
    try {
      const response = await fetch('/api/memories', { method: 'POST', credentials: 'same-origin', headers: { 'Content-Type': 'application/json', 'x-asechka-memories': '1' }, body: JSON.stringify({ ...input, operationId }), signal: AbortSignal.timeout(65000) });
      if (response.status === 401) throw new Error('Our little door locked. Copy your words, then sign in again in another tab before retrying.');
      const content = await response.json();
      if (!response.ok) throw new Error(content.error || 'This memory couldn’t be saved. Your draft is still here.');
      if (content.version !== 1 || !Array.isArray(content.quotes) || !Array.isArray(content.photos)) throw new Error('We couldn’t confirm the save. Try again; we’ll keep just one copy.');
      onSaved(content); dialog.close();
      for (const { note } of toolbars) note.textContent = action.startsWith('remove') ? 'Removed from our shared collection.' : 'Saved for both of us ♡';
    } catch (error) {
      message(['TimeoutError', 'AbortError', 'TypeError', 'SyntaxError'].includes(error.name) ? 'The connection took a little break. Your draft is still here. Try saving again; we’ll keep just one copy.' : error.message, true);
    } finally { setBusy(false); }
  }
  form.addEventListener('submit', event => { event.preventDefault(); submit(`${editing ? 'update' : 'add'}${kind}`); });
  remove.addEventListener('click', () => confirmRemove(true));
  dialog.querySelector('.memory-keep').addEventListener('click', () => { if (removalOnly) dialog.close(); else confirmRemove(false); });
  dialog.querySelector('.memory-confirm-remove').addEventListener('click', () => submit(`remove${kind}`));
  for (const button of [close, dialog.querySelector('.memory-cancel')]) button.addEventListener('click', () => { if (!busy) dialog.close(); });
  dialog.addEventListener('click', event => { if (event.target === dialog && !busy) dialog.close(); });
  dialog.addEventListener('cancel', event => { if (busy) event.preventDefault(); });
  dialog.addEventListener('close', () => {
    document.body.classList.remove('dialog-open');
    const attribute = removalOnly ? 'data-memory-remove' : 'data-memory-edit';
    const replacement = editing ? [...document.querySelectorAll(`[${attribute}]`)].find(button => button.getAttribute(attribute) === editing.editKey) : null;
    (replacement || (opener?.isConnected ? opener : toolbars.find(toolbar => toolbar.type === kind)?.button))?.focus({ preventScroll: true });
    preview.removeAttribute('src'); photoData = undefined;
    removalPreview.querySelector('img').removeAttribute('src');
    removalPreview.querySelector('p').textContent = '';
  });
  return {
    setPhotoCollection(collection) {
      photoCollection = collection === 'photography' ? 'photography' : 'memories';
      for (const { button, type } of toolbars) if (type === 'Photo') button.textContent = photoCollection === 'photography' ? '+ Add photography' : '+ Add a picture';
    },
    update(content) {
      loaded = true; writable = content.writable === true;
      for (const { button, note } of toolbars) {
        button.disabled = !writable;
        note.textContent = writable ? 'A little addition, shared with both of us.' : 'Shared saving is taking a break. Our memories are safe.';
      }
    },
    cardActions(type, item) {
      if (!loaded || !writable || !item.editKey || !document.body.classList.contains('collection-page')) return null;
      const actions = make('div', 'memory-card-actions');
      const button = make('button', 'memory-edit', 'Edit');
      button.type = 'button'; button.dataset.memoryEdit = item.editKey;
      button.setAttribute('aria-label', type === 'Quote' ? `Edit quote: ${item.text.slice(0, 70)}` : `Edit picture: ${item.caption || 'A moment with you'}`);
      button.addEventListener('click', () => open(type, item, button));
      const removeButton = make('button', 'memory-card-remove', 'Remove');
      removeButton.type = 'button'; removeButton.dataset.memoryRemove = item.editKey;
      removeButton.setAttribute('aria-label', type === 'Quote' ? `Remove quote: ${item.text.slice(0, 70)}` : `Remove picture: ${item.caption || 'A moment with you'}`);
      removeButton.addEventListener('click', () => open(type, item, removeButton, 'remove'));
      actions.append(button, removeButton); return actions;
    },
  };
}
