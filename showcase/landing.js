// Hero demo: a short loop of the core move. Steps match the CSS in landing.css.
const demo = document.getElementById("demo");
const draft = document.getElementById("draft");
const keys = document.getElementById("keys");
const reply = "can't sat, maybe sunday?";

for (const row of ["qwertyuiop", "asdfghjkl", "zxcvbnm"]) {
  const line = document.createElement("div");
  for (const letter of row) {
    const key = document.createElement("span");
    key.textContent = letter;
    line.append(key);
  }
  keys.append(line);
}

// Step, milliseconds to stay there. Step 3 types the reply.
const timeline = [[0, 700], [1, 1300], [2, 1600], [3, 0], [4, 1100], [5, 2600], [6, 2400]];

function show(step) {
  demo.dataset.step = String(step);
  if (step < 3 || step === 6) draft.textContent = "";
}

async function type() {
  for (let i = 1; i <= reply.length; i++) {
    draft.textContent = reply.slice(0, i);
    await wait(55);
  }
  await wait(500);
}

const wait = ms => new Promise(resolve => setTimeout(resolve, ms));

async function loop() {
  for (;;) {
    for (const [step, ms] of timeline) {
      show(step);
      if (step === 3) await type();
      else await wait(ms);
    }
  }
}

if (matchMedia("(prefers-reduced-motion: reduce)").matches) {
  // Show the finished exchange without movement.
  show(5);
  draft.textContent = reply;
} else {
  loop();
}

// On phones, keep the download button within reach between the first and last ones.
const sticky = document.getElementById("sticky");
const nearby = new Set();
const watch = new IntersectionObserver(entries => {
  for (const {target, isIntersecting} of entries) {
    if (isIntersecting) nearby.add(target);
    else nearby.delete(target);
  }
  sticky.hidden = nearby.size > 0;
});
for (const link of document.querySelectorAll(".actions .pill, .top .pill, .join, .foot")) watch.observe(link);
