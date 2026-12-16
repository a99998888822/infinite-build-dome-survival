"use strict";

const $ = (id) => document.getElementById(id);
const audio = $("audio");
const canvas = $("waveform");
const state = {
  assets: [], results: [], selections: [], asset: null, clip: null, track: null,
  peaks: [], busy: false, offset: 0, searchNumber: 0, assetButtons: new Map(),
  clipButtons: new Map(), staging: null, targetHint: null,
};
const modeLabels = {preset: "音效库试听", make: "文字生成", build: "分层拼装", recipe: "配方渲染"};
const statusLabels = {
  active: "项目资源", legacy: "备用", reference: "参考", bgm: "BGM",
  missing: "文件缺失", disabled: "项目已停用",
};
const exampleRecipe = {
  name: "door_impact",
  says: "a heavy door slam with a short low rumble",
  layers: [
    {sound: "door/shut", at: 0, pitch: -3},
    {source: "noise", color: "brown", dur: 0.6, at: 0.04, lowpass: 160, gain: -12, decay: 0.35},
  ],
};
let noticeTimer;

function element(tag, className, value) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (value !== undefined) node.textContent = value;
  return node;
}

function button(label, className, action) {
  const node = element("button", className, label);
  node.type = "button";
  node.addEventListener("click", action);
  return node;
}

function option(label, value) {
  return new Option(label, value);
}

async function api(path, data) {
  const options = data === undefined ? undefined : {
    method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(data),
  };
  const response = await fetch(path, options);
  const result = await response.json();
  if (!response.ok) throw new Error(result.error || response.statusText);
  return result;
}

function notice(message) {
  $("notice").textContent = message;
  $("notice").hidden = !message;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => { $("notice").hidden = true; }, 3200);
}

function message(node, text) {
  node.textContent = text;
  node.hidden = !text;
}

function errorText(error) {
  return error.message === "Failed to fetch" ? "连接中断。请重新打开音效工作台。" : error.message;
}

function seconds(value, digits = 2) {
  return Number.isFinite(value) ? value.toFixed(digits) : "—";
}

function renderAssetFilters() {
  const select = $("asset-category");
  const value = select.value;
  const categories = [...new Set(state.assets.map((asset) => asset.category))];
  select.replaceChildren(option("所有分类", ""), ...categories.map((name) => option(name, name)));
  if (categories.includes(value)) select.value = value;
  const music = state.assets.filter((asset) => asset.status === "bgm").length;
  const sfx = state.assets.filter((asset) => asset.exists && asset.target && asset.status !== "bgm").length;
  const missing = state.assets.filter((asset) => asset.status === "missing").length;
  $("inventory-summary").textContent = sfx + " 音效 · " + music + " BGM · " + missing + " 缺失";
}

function renderAssets() {
  const query = $("asset-query").value.trim().toLowerCase();
  const category = $("asset-category").value;
  const matches = state.assets.filter((asset) =>
    (!category || category === asset.category) &&
    [asset.title, asset.path, asset.description, ...(asset.uses || [])].join(" ").toLowerCase().includes(query)
  );
  state.assetButtons.clear();
  const rows = matches.map((asset) => {
    const row = element("div", "asset-row");
    const play = button("", "asset-play", () => selectAsset(asset, true));
    play.append(element("span", "play-icon"));
    play.setAttribute("aria-label", "试听 " + asset.title);
    play.disabled = !asset.url;
    const pick = button("", "asset-select", () => selectAsset(asset, false));
    pick.title = asset.title + " · " + asset.path + " · " + asset.category;
    pick.append(
      element("span", "asset-name", asset.title),
      element("span", "asset-file", asset.path.split("/").pop())
    );
    row.append(play, pick, element("span", "asset-length", asset.status === "disabled" ?
      (asset.exists ? "停用" : "停用 · 缺失") : asset.exists ? seconds(asset.seconds, 1) + "s" : "缺失"));
    state.assetButtons.set(asset.path, {row, play, pick});
    return row;
  });
  $("asset-list").replaceChildren(...(rows.length ? rows : [element("p", "empty", "没有符合条件的项目音频。")]));
  $("visible-assets").textContent = matches.length + " 项";
  updatePlayerButtons();
}

function updatePlayerButtons() {
  const isPlaying = !audio.paused;
  const track = state.track;
  $("play").classList.toggle("is-playing", isPlaying);
  $("play").setAttribute("aria-label", isPlaying ? "暂停" : "播放");
  $("compare-a").classList.toggle("active", track?.kind === "asset");
  $("compare-b").classList.toggle("active", track?.kind === "candidate");
  $("compare-a").setAttribute("aria-pressed", String(track?.kind === "asset"));
  $("compare-b").setAttribute("aria-pressed", String(track?.kind === "candidate"));
  $("compare-a").disabled = !state.asset?.url;
  $("compare-b").disabled = !state.clip;
  $("stage-current").disabled = !state.clip;
  for (const [path, {row, play, pick}] of state.assetButtons) {
    const selected = state.asset?.path === path;
    row.classList.toggle("is-selected", selected);
    play.classList.toggle("is-playing", isPlaying && track?.kind === "asset" && track.key === path);
    pick.setAttribute("aria-pressed", String(selected));
  }
  for (const [id, {row, play}] of state.clipButtons) {
    const active = track?.kind === "candidate" && track.key === id;
    row.classList.toggle("active", active);
    play.textContent = active && isPlaying ? "暂停" : "试听";
  }
}

function selectAsset(asset, play, explicit = true) {
  state.asset = asset;
  if (explicit) state.targetHint = asset.target ? asset.path : null;
  chooseTrack("asset", asset, play ? "toggle" : null);
}

function selectClip(clip, play = "toggle") {
  state.clip = clip;
  chooseTrack("candidate", clip, play);
}

function chooseTrack(kind, row, play) {
  const key = kind === "asset" ? row.path : row.id;
  if (state.track?.kind !== kind || state.track.key !== key || state.track.row !== row) {
    const track = {kind, key, row};
    state.track = track;
    state.peaks = [];
    audio.pause();
    if (row.url) audio.src = row.url;
    else audio.removeAttribute("src");
    audio.load();
    $("loop").checked = Boolean(row.loop);
    audio.loop = $("loop").checked;
    $("loop").disabled = !row.url;
    $("play").disabled = !row.url;
    $("seek").disabled = !row.url;
    $("track-origin").textContent = kind === "asset" ? row.category + " · " + statusLabels[row.status] : "Earshot · 候选";
    $("track-title").textContent = kind === "asset" ? row.title : row.title + " · 版本 " + row.index;
    $("track-path").textContent = kind === "asset" ? "res://" + row.path : row.file;
    const specs = row.rate ? [row.rate / 1000 + " kHz", row.channels === 1 ? "单声道" : row.channels + " 声道"] : [];
    if (row.gain_db != null) specs.push("游戏增益 " + row.gain_db + " dB");
    if (row.lufs != null) specs.push(Math.round(row.lufs) + " LUFS");
    $("track-spec").textContent = specs.join(" · ");
    const uses = row.uses?.length ? "使用位置 " + row.uses.join(" / ") : "";
    const warnings = row.warnings?.length ? "Earshot 检查 " + row.warnings.join(" / ") : "";
    message($("asset-note"), [row.description, uses, warnings].filter(Boolean).join(" · "));
    if (row.url) {
      const params = new URLSearchParams({kind, id: key});
      api("/api/waveform?" + params).then(({peaks}) => {
        if (state.track === track) {
          state.peaks = peaks;
          drawWaveform();
        }
      }).catch(() => {});
    }
    renderRuler();
    updateTime();
  }
  if (play === "restart") {
    if (Number.isFinite(audio.duration)) audio.currentTime = 0;
    startPlayback();
  } else if (play === "toggle") {
    togglePlayback();
  }
  updatePlayerButtons();
}

function startPlayback() {
  if (state.track?.row.url) {
    audio.play().catch((error) => {
      if (error.name !== "AbortError") notice(error.name === "NotAllowedError" ? "点播放器的播放键试听。" : "无法播放这份音频。");
    });
  }
}

function togglePlayback() {
  if (audio.paused) startPlayback();
  else audio.pause();
}

function duration() {
  return Number.isFinite(audio.duration) ? audio.duration : state.track?.row.seconds ?? 0;
}

function renderRuler() {
  const total = duration();
  $("ruler").replaceChildren(...[0, 0.25, 0.5, 0.75, 1].map((fraction) =>
    element("span", "", seconds(total * fraction, total >= 10 ? 1 : 2) + "s")
  ));
}

function updateTime() {
  const total = duration();
  const position = audio.currentTime || 0;
  $("time").textContent = seconds(position) + " / " + seconds(total) + " s";
  $("seek").value = total ? Math.min(1000, Math.floor(1000 * position / total)) : 0;
  $("seek").setAttribute("aria-valuetext", seconds(position) + " 秒");
  drawWaveform();
}

function drawWaveform() {
  const scale = window.devicePixelRatio || 1;
  const width = Math.max(1, Math.round(canvas.clientWidth * scale));
  const height = Math.max(1, Math.round(canvas.clientHeight * scale));
  if (canvas.width !== width) canvas.width = width;
  if (canvas.height !== height) canvas.height = height;
  const context = canvas.getContext("2d");
  context.clearRect(0, 0, width, height);
  const mid = height / 2;
  context.fillStyle = "#252e36";
  for (let tick = 1; tick < 4; tick++) context.fillRect(width * tick / 4, 0, scale, height);
  context.fillRect(0, mid, width, scale);
  const played = duration() ? audio.currentTime / duration() : 0;
  const span = width / state.peaks.length;
  const peakMax = Math.max(0.03, ...state.peaks);
  for (const [index, peak] of state.peaks.entries()) {
    const amplitude = Math.max(scale, (peak / peakMax) * height * 0.42);
    context.fillStyle = index / state.peaks.length <= played ? "#d4f491" : "#60776a";
    context.fillRect(index * span, mid - amplitude, Math.max(scale, span * 0.63), amplitude * 2);
  }
}

for (const event of ["play", "pause", "ended"]) audio.addEventListener(event, updatePlayerButtons);
for (const event of ["timeupdate", "seeking", "emptied"]) audio.addEventListener(event, updateTime);
audio.addEventListener("loadedmetadata", () => { renderRuler(); updateTime(); });
new ResizeObserver(drawWaveform).observe(canvas);
$("play").addEventListener("click", togglePlayback);
$("loop").addEventListener("change", () => { audio.loop = $("loop").checked; });
$("seek").addEventListener("input", () => {
  if (Number.isFinite(audio.duration)) audio.currentTime = audio.duration * Number($("seek").value) / 1000;
});
$("compare-a").addEventListener("click", () => chooseTrack("asset", state.asset, "restart"));
$("compare-b").addEventListener("click", () => selectClip(state.clip, "restart"));
$("stage-current").addEventListener("click", () => showStage(state.clip));
$("asset-query").addEventListener("input", renderAssets);
$("asset-category").addEventListener("change", renderAssets);

function openTab(tab, focus = false) {
  for (const item of document.querySelectorAll('[role="tab"]')) {
    const active = item.id === "tab-" + tab;
    item.setAttribute("aria-selected", String(active));
    item.tabIndex = active ? 0 : -1;
    $(item.getAttribute("aria-controls")).hidden = !active;
    if (active && focus) item.focus();
  }
}

const tabs = [...document.querySelectorAll('[role="tab"]')];
tabs.forEach((tab, index) => {
  tab.addEventListener("click", () => openTab(tab.id.slice(4)));
  tab.addEventListener("keydown", (event) => {
    const next = {ArrowRight: (index + 1) % tabs.length, ArrowLeft: (index + tabs.length - 1) % tabs.length,
      Home: 0, End: tabs.length - 1}[event.key];
    if (next !== undefined) {
      event.preventDefault();
      openTab(tabs[next].id.slice(4), true);
    }
  });
});

function renderCatalogue(rows, count) {
  const cards = rows.map((row) => {
    const card = element("article", "preset");
    const name = element("div", "preset-name");
    const description = row.says[0];
    name.append(element("h3", "", row.id), element("p", "", description));
    name.title = description;
    const actions = element("div", "preset-actions");
    const audition = button("试听", "ghost render-button", () => runJob({mode: "preset", sound: row.id}));
    audition.disabled = state.busy;
    audition.setAttribute("aria-label", "试听 " + row.id);
    const add = button("＋ 层", "ghost", () => addLayer(row.id));
    add.setAttribute("aria-label", "添加配方层 " + row.id);
    actions.append(audition, add);
    card.append(name, actions);
    return card;
  });
  const start = state.offset + 1;
  $("catalogue-list").replaceChildren(...(cards.length ? cards : [element("p", "empty", "没有找到匹配的设计。")]));
  $("catalogue-list").scrollTop = 0;
  $("page-summary").textContent = count ? start + "–" + (start + cards.length - 1) + " / " + count : "0 项";
  $("prev-page").disabled = !state.offset;
  $("next-page").disabled = state.offset + cards.length >= count;
}

async function loadCatalogue(offset = 0) {
  const number = ++state.searchNumber;
  const params = new URLSearchParams({
    q: $("catalogue-query").value.trim(), domain: $("domain").value, offset,
  });
  try {
    const {rows, count} = await api("/api/catalogue?" + params);
    if (number !== state.searchNumber) return;
    state.offset = offset;
    renderCatalogue(rows, count);
  } catch (error) {
    if (number === state.searchNumber) message($("error-banner"), errorText(error));
  }
}

$("catalogue-form").addEventListener("submit", (event) => {
  event.preventDefault();
  loadCatalogue();
});
$("domain").addEventListener("change", () => loadCatalogue());
document.querySelectorAll("[data-query]").forEach((item) => item.addEventListener("click", () => {
  $("catalogue-query").value = item.dataset.query;
  loadCatalogue();
}));
$("prev-page").addEventListener("click", () => loadCatalogue(Math.max(0, state.offset - 12)));
$("next-page").addEventListener("click", () => loadCatalogue(state.offset + 12));

function renderCandidates() {
  state.clipButtons.clear();
  const groups = state.results.map((result) => {
    const group = element("article", "result-group");
    const heading = element("div", "result-heading");
    const label = element("div");
    label.append(element("h3", "", result.sound), element("p", "", modeLabels[result.mode] + " · " + result.prompt));
    heading.append(label);
    if (result.recipe) {
      heading.append(button("编辑配方", "ghost", () => {
        writeRecipe(result.recipe);
        openTab("build");
        $("recipe-details").open = true;
        $("recipe-details").scrollIntoView({block: "nearest"});
      }));
    }
    group.append(heading);
    for (const clip of result.clips) {
      const row = element("div", "clip-row");
      const metrics = ["版本 " + clip.index, seconds(clip.seconds) + " s"];
      if (clip.loop) metrics.push("循环");
      if (clip.lufs != null) metrics.push(Math.round(clip.lufs) + " LUFS");
      const entry = state.selections.find((selection) => selection.candidate === clip.id);
      const actions = element("div", "clip-actions");
      const play = button("试听", "ghost", () => selectClip(clip));
      const stage = button(entry ? "已入选" : "入选", "ghost", () => showStage(clip));
      actions.append(play, stage);
      row.append(element("p", "", metrics.join(" · ")), actions);
      group.append(row);
      state.clipButtons.set(clip.id, {row, play});
    }
    const detail = element("details");
    detail.append(element("summary", "", "Earshot 结果"), element("pre", "", result.summary));
    if (result.also.length) {
      const alternatives = element("div", "alternative-buttons");
      for (const id of result.also) {
        const audition = button(id, "ghost render-button", () => runJob({mode: "preset", sound: id}));
        audition.disabled = state.busy;
        alternatives.append(audition);
      }
      detail.append(alternatives);
    }
    group.append(detail);
    return group;
  });
  $("candidate-count").textContent = state.clipButtons.size;
  $("candidate-list").replaceChildren(...(groups.length ? groups :
    [element("p", "empty", "试听库里的设计，或用文字生成、拼装第一份候选。")]));
  updatePlayerButtons();
}

function jobStatus(text, failed = false) {
  $("job-state").classList.toggle("failed", failed);
  message($("job-state"), text);
}

function setBusy(value) {
  state.busy = value;
  document.querySelectorAll(".render-button").forEach((control) => { control.disabled = value; });
}

async function waitForJob(job) {
  while (job.status === "queued" || job.status === "running") {
    await new Promise((resolve) => setTimeout(resolve, 900));
    job = await api("/api/job?id=" + encodeURIComponent(job.id));
  }
  if (job.status !== "done") throw new Error(job.error || "Earshot 渲染失败。");
  return job.result;
}

async function runJob(request, existing = null) {
  if (state.busy) return;
  setBusy(true);
  jobStatus("Earshot 正在渲染。首次生成可能需要多等一会儿。");
  try {
    const job = existing || await api("/api/jobs", request);
    const result = await waitForJob(job);
    if (!state.results.some((row) => row.id === result.id)) state.results.unshift(result);
    if (result.recipe && request?.mode === "build") writeRecipe(result.recipe);
    renderCandidates();
    selectClip(result.clips[0], request?.mode === "preset" ? "restart" : null);
    jobStatus("渲染完成 · " + result.clips.length + " 个候选");
  } catch (error) {
    jobStatus(errorText(error), true);
  } finally {
    setBusy(false);
  }
}

$("make-form").addEventListener("submit", (event) => {
  event.preventDefault();
  const loop = $("make-loop").value;
  runJob({mode: "make", prompt: $("make-prompt").value.trim(),
    count: $("make-count").valueAsNumber, duration: $("make-duration").valueAsNumber || null,
    loop: loop ? loop === "yes" : null});
});
$("build-form").addEventListener("submit", (event) => {
  event.preventDefault();
  const parts = $("build-parts").value.split("\n").map((part) => part.trim()).filter(Boolean);
  runJob({mode: "build", prompt: $("build-prompt").value.trim(), parts});
});

function readRecipe() {
  const parsed = JSON.parse($("recipe-json").value);
  if (!parsed || typeof parsed !== "object" || !Array.isArray(parsed.layers) ||
      !parsed.layers.every((layer) => layer && typeof layer === "object" && !Array.isArray(layer))) {
    throw new Error("配方需要包含 layers 数组，每层是一项对象。");
  }
  return parsed;
}

function writeRecipe(recipe) {
  $("recipe-json").value = JSON.stringify(recipe, null, 2);
  renderLayers(recipe);
}

function addLayer(sound) {
  try {
    const recipe = readRecipe();
    if (recipe.layers.length >= 12) throw new Error("Earshot 配方最多支持 12 层。");
    recipe.layers.push({sound, at: 0, gain: recipe.layers.length ? -6 : 0});
    writeRecipe(recipe);
    notice("已加入配方 · " + recipe.layers.length + " 层");
  } catch (error) {
    notice("配方读取失败 · " + errorText(error));
  }
}

function renderLayers(recipe) {
  const labels = [["at", "起始（秒）"], ["gain", "增益（dB）"], ["pitch", "音高（半音）"]];
  const rows = recipe.layers.map((layer, index) => {
    const row = element("div", "layer-row");
    row.append(element("code", "", layer.sound || layer.source || layer.recipe || "第 " + (index + 1) + " 层"));
    for (const [key, label] of labels) {
      const field = element("label", "", label);
      const input = element("input");
      input.type = "number";
      input.step = "any";
      input.value = layer[key] ?? 0;
      input.setAttribute("aria-label", "第 " + (index + 1) + " 层 · " + label);
      input.addEventListener("change", () => {
        if (!Number.isFinite(input.valueAsNumber)) return;
        layer[key] = input.valueAsNumber;
        $("recipe-json").value = JSON.stringify(recipe, null, 2);
      });
      field.append(input);
      row.append(field);
    }
    const remove = button("×", "icon-button", () => {
      recipe.layers.splice(index, 1);
      writeRecipe(recipe);
    });
    remove.setAttribute("aria-label", "移除第 " + (index + 1) + " 层");
    row.append(remove);
    return row;
  });
  $("layer-list").replaceChildren(...(rows.length ? rows : [element("p", "empty", "尚未添加声音层。")]));
}

$("recipe-example").addEventListener("click", () => writeRecipe(structuredClone(exampleRecipe)));
$("recipe-json").addEventListener("change", () => {
  try {
    renderLayers(readRecipe());
  } catch (error) {
    $("layer-list").replaceChildren(element("p", "form-message", errorText(error)));
  }
});
$("render-recipe").addEventListener("click", () => {
  try {
    runJob({mode: "recipe", recipe: readRecipe()});
  } catch (error) {
    jobStatus("配方读取失败 · " + errorText(error), true);
  }
});

function showStage(clip, fromUnassigned = false) {
  state.staging = clip;
  const target = $("stage-target");
  const targets = state.assets.filter((asset) => asset.target).map((asset) =>
    option(asset.title + " · " + asset.path.replace(/^assets\/audio\//, "") +
      (asset.exists ? "" : "（缺失）"), asset.path)
  );
  target.replaceChildren(option("暂不指定 · 作为新音效收集", ""), ...targets);
  target.value = state.targetHint || "";
  $("stage-clip").textContent = clip.title + " · 版本 " + clip.index + " · " + seconds(clip.seconds) + " s";
  message($("stage-message"), "");
  updateStageTarget();
  if (fromUnassigned) {
    $("stage-note").value = state.selections.find((row) => !row.target && row.candidate === clip.id)?.note || "";
  }
  $("stage-dialog").showModal();
}

function updateStageTarget() {
  const target = $("stage-target").value;
  const entry = state.selections.find((item) =>
    target ? item.target === "res://" + target : !item.target && item.candidate === state.staging?.id
  );
  const unassigned = state.selections.find((row) => !row.target && row.candidate === state.staging?.id);
  $("stage-note").value = entry?.note ?? unassigned?.note ?? "";
  $("stage-target-note").textContent = target ?
    "res://" + target + (entry ? " · 该目标已有候选，本次入选会更新清单。" : "") :
    "在入选清单里保留这份候选，稍后可为它指定项目目标。";
}

$("stage-target").addEventListener("change", updateStageTarget);
$("stage-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  $("stage-submit").disabled = true;
  try {
    state.selections = await api("/api/stage", {
      candidate: state.staging.id, target: $("stage-target").value, note: $("stage-note").value,
    });
    $("stage-dialog").close();
    renderSelections();
    renderCandidates();
    notice("已保存到入选目录");
  } catch (error) {
    message($("stage-message"), errorText(error));
  } finally {
    $("stage-submit").disabled = false;
  }
});

function renderSelections() {
  $("selection-count").textContent = state.selections.length;
  const rows = state.selections.map((entry) => {
    const row = element("article", "selection-row");
    const info = element("div");
    info.append(element("strong", "", entry.target_title || entry.sound),
      element("p", "", entry.target || "新增音效 · 待指定目标"), element("code", "", entry.file));
    if (entry.note) info.append(element("p", "", entry.note));
    const actions = element("div", "clip-actions");
    const clip = state.results.flatMap((result) => result.clips).find((item) => item.id === entry.candidate);
    if (clip) actions.append(button("试听", "ghost", () => {
      $("selection-dialog").close();
      selectClip(clip, "restart");
    }));
    if (clip && !entry.target) actions.append(button("指定目标", "ghost", () => {
      $("selection-dialog").close();
      showStage(clip, true);
    }));
    actions.append(button("移出", "ghost", async (event) => {
      event.currentTarget.disabled = true;
      try {
        state.selections = await api("/api/unstage", {id: entry.id});
        renderSelections();
        renderCandidates();
      } catch (error) {
        message($("selection-message"), errorText(error));
        row.querySelector("button:last-child").disabled = false;
      }
    }));
    row.append(info, actions);
    return row;
  });
  $("selection-list").replaceChildren(...(rows.length ? rows : [element("p", "empty", "试听后点候选旁的「入选」，即可保存音频与替换目标。")]));
}

$("open-selection").addEventListener("click", () => {
  message($("selection-message"), "");
  renderSelections();
  $("selection-dialog").showModal();
});
$("copy-path").addEventListener("click", async () => {
  const field = $("output-path");
  try {
    await navigator.clipboard.writeText(field.value);
    message($("selection-message"), "");
    notice("已复制入选目录");
  } catch {
    field.focus();
    field.select();
  }
});
document.querySelectorAll("[data-close]").forEach((control) => control.addEventListener("click", () =>
  $(control.dataset.close).close()
));

function loadState(data, initial = false) {
  state.assets = data.assets;
  state.results = data.results;
  state.selections = data.selections;
  $("output-path").value = data.output;
  $("earshot-state").classList.add("online");
  $("earshot-state").replaceChildren(element("i"), "Earshot " + data.earshot + " · 本地");
  $("catalogue-total").textContent = data.catalogue_count + " 种设计";
  renderAssetFilters();
  renderAssets();
  renderCandidates();
  renderSelections();
  if (initial) {
    const asset = state.assets.find((row) => row.path.endsWith("/player_walk.wav")) || state.assets.find((row) => row.url);
    if (asset) selectAsset(asset, false, false);
    if (data.jobs.length) runJob(null, data.jobs[0]);
  } else if (state.asset) {
    state.asset = state.assets.find((row) => row.path === state.asset.path) || null;
    if (state.asset && state.track?.kind === "asset") selectAsset(state.asset, false, false);
  }
}

$("refresh").addEventListener("click", async () => {
  $("refresh").disabled = true;
  try {
    loadState(await api("/api/refresh", {}));
    message($("error-banner"), "");
    notice("项目音频已刷新");
  } catch (error) {
    message($("error-banner"), errorText(error));
  } finally {
    $("refresh").disabled = false;
  }
});

writeRecipe({name: "custom_mix", layers: []});
Promise.all([api("/api/state").then((data) => loadState(data, true)), loadCatalogue()])
  .catch((error) => {
    $("earshot-state").textContent = "连接失败";
    message($("error-banner"), errorText(error));
  });
