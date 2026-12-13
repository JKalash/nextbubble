const $ = selector => document.querySelector(selector);
const screens = Object.entries(chapters).flatMap(([topic, entries]) =>
  Object.entries(entries).map(([id, title]) => ({id, title, topic})));
const tour = {
  Situations: ["Pick a situation.", "Try any of three fictional conversations before setup. You can also explore the app or go straight to adding the keyboard."],
  SpanishPreview: ["Does Saturday work?", "Lucía isn’t sure about Friday. Check the Spanish preview, then decide whether to use it or keep your English."],
  SamReview: ["What did Sam agree to?", "Fix the speaker on the question about Jake. Leave the door code out of the three lines you use."],
  DaniIntent: ["Your decision first.", "Dani needs cover on Saturday. Choose how you want to answer, then try three ways to phrase it."],
  PracticeMeaning: ["Still around?", "Try a fictional chat before installing the keyboard. In this example, a match in Madrid writes in Spanish. Tap See meaning in the app to read the line in English."],
  PracticeTranslation: ["Your words first.", "Type “maybe later” and preview the Spanish. Use it, change it or keep the English. This practice chat stays out of your real conversations."],
  PracticeIdeas: ["Need an idea?", "Try “I’m stuck” and swipe between three possible replies. Check the meaning, then insert one to edit or write your own."],
  OpenAIPracticeChoices: ["Which would you send?", "After three turns, compare two versions of the same thought in your language. You can pick one, rewrite it or choose neither."],
  VoiceEditPreference: ["You took out the emoji.", "If you turn on edit learning, repeated changes can guide future replies. These two examples stay on your iPhone. You can pause learning or delete either edit."],
  MatchResult: ["Coffee after five?", "Mira suggests three. You’re at work until five. Choose Mira’s saved conversation and the keyboard can use that detail in your reply."],
  MatchContext: ["See what went into it.", "Open the messages behind a suggestion. You can go back to just the latest message if the earlier conversation doesn’t fit."],
  SpanishPanel: ["Read both sides.", "Lucía’s invitation and the replies appear with English meanings. Pick a reply and only the Spanish goes into your draft."],
  TourAlex: ["Take a moment.", "Alex’s messages feel mixed. Ask for perspective before deciding whether you want to reply."],
  ShareOmission: ["Leave a line out.", "Share a screenshot, hide the name and uncheck the appointment. Keep just the messages about coffee."],
  GroupSelection: ["Change the audience.", "A colleague needs cover. Pick the corrected shift and meeting point without including why they can’t make it."],
  GroupResults: ["Check the details.", "Compare the three group messages. Copy one to edit in your chat when you’re ready."],
  SavedWording: ["Make it sound like you.", "Change a reply and tap Remember to save your wording for this conversation. You can undo that choice."]
};
const dialog = $("dialog");
const grid = $("#grid");
const search = $("input");
let topic = "All", visible, sequence, index, touring;
for (const name of ["All", ...Object.keys(chapters)]) {
  const button = document.createElement("button");
  button.textContent = name;
  button.onclick = () => { topic = name; render(); };
  $("#filters").append(button);
}
function render() {
  for (const button of $("#filters").children)
    button.setAttribute("aria-pressed", button.textContent === topic);
  visible = screens.filter(s => (topic === "All" || topic === s.topic) &&
    [s.topic, s.title, s.id].join(" ").toLowerCase().includes(search.value.trim().toLowerCase()));
  $("#count").textContent = visible.length ? visible.length + (visible.length === 1 ? " screen" : " screens") : "No matches. Try another topic or search.";
  grid.replaceChildren();
  for (const s of visible) {
    const card = document.createElement("button");
    card.className = "card";
    card.innerHTML = '<img loading="lazy" alt="" src="screens/' + s.id + '.webp"><span>' + s.topic + '</span>' + s.title;
    card.onclick = () => openScreen(s.id, visible);
    grid.append(card);
  }
}
function openScreen(id, list = screens, guided = false) {
  touring = guided;
  sequence = list;
  index = list.findIndex(s => s.id === id);
  if (index < 0) return;
  if (!dialog.open) dialog.showModal();
  show(index);
}
function show(i) {
  index = (i + sequence.length) % sequence.length;
  const {id, topic, title} = sequence[index];
  const [heading, text] = touring ? tour[id] : [title, ""];
  $("#position").textContent = (touring ? "Tour" : topic) + "  /  " + (index + 1) + " of " + sequence.length;
  $("#title").textContent = heading;
  $("#description").textContent = text;
  $("#zoom img").alt = title;
  $("#zoom img").src = $("#zoom").href = "screens/" + id + ".webp";
  $("#next").textContent = index === sequence.length - 1 ? "Done" : "Next →";
  $("#prev").hidden = sequence.length === 1;
  history.replaceState(null, "", "#" + id);
}
$("#phone").onclick = () => openScreen("MatchResult");
$("#tour").onclick = () => {
  const steps = Object.keys(tour).map(id => screens.find(s => s.id === id));
  openScreen(steps[0].id, steps, true);
};
$("#close").onclick = () => dialog.close();
$("#prev").onclick = () => show(index - 1);
$("#next").onclick = () => index === sequence.length - 1 ? dialog.close() : show(index + 1);
dialog.onclose = () => history.replaceState(null, "", location.pathname + location.search);
dialog.onkeydown = e => {
  if (e.key === "ArrowRight") show(index + 1);
  if (e.key === "ArrowLeft") show(index - 1);
};
search.oninput = render;
render();
if (location.hash) {
  const links = new Map(Object.entries({
    FirstLaunch: "TourWelcome", FinishAtFive: "TourNoor", Spanish: "TourMarta", Advice: "TourAlex",
    Setup: "SetupMode", FreshSetup: "Setup1", ManualSetup: "Setup4", LiveSetup: "SetupReady"
  }));
  const id = location.hash.slice(1);
  openScreen(links.get(id) ?? id);
}
