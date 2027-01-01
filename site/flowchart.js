import {link, route, workflows} from "./ui.js";

function svg(tag, attrs) {
  const node = document.createElementNS("http://www.w3.org/2000/svg", tag);
  for (const [name, value] of Object.entries(attrs)) node.setAttribute(name, value);
  return node;
}

// The stage and its count are separate, keyboard-accessible links.
function linkStage(node, workflow, total) {
  const title = node.querySelector("h3");
  const skill = link(title.textContent, `index.html?doc=skills/${workflow.skill}/SKILL.md`, "flow-skill");
  skill.setAttribute("aria-label", `${title.textContent} skill`);
  const book = svg("svg", {"aria-hidden": true, width: 18, height: 18});
  book.append(svg("use", {href: "#flow-book"}));
  skill.prepend(book);
  title.replaceChildren(skill);
  const papers = link(`${total} ${node.dataset.unit}`, route({workflow: workflow.id}), "flow-count");
  papers.setAttribute("aria-label", `${papers.textContent} · Browse ${workflow.name.toLowerCase()}`);
  node.append(papers);
}

// Match the TikZ branches to the actual card edges after wrapping, zoom or resize.
function draw(map, nodes) {
  const lines = map.querySelector(".flow-lines");
  if (!lines.clientWidth) return; // Cards view or narrow layout.
  const origin = map.getBoundingClientRect();
  const box = {};
  for (const [id, node] of Object.entries(nodes)) {
    const rect = node.getBoundingClientRect();
    const l = rect.left - origin.left, t = rect.top - origin.top;
    box[id] = {id, l, t, r: l + rect.width, b: t + rect.height, x: l + rect.width / 2, y: t + rect.height / 2};
  }
  const group = lines.querySelector("g");
  group.replaceChildren();
  function edge(a, b, path, both = false) {
    const branch = svg("g", {"data-from": a.id, "data-to": b.id});
    const line = svg("path", {d: path, "marker-end": "url(#flow-tip)"});
    if (both) line.setAttribute("marker-start", "url(#flow-tip)");
    branch.append(line);
    group.append(branch);
    return branch;
  }
  function label(branch, answer, x, y, anchor = "middle") {
    // The mobile and screen-reader descriptions supply the same branch counts.
    const total = nodes[branch.dataset.from].querySelector(`[data-branch="${answer}"]`);
    const tag = svg("text", {x, y, "text-anchor": anchor});
    tag.textContent = total ? `${answer}, ${total.textContent}` : answer;
    branch.append(tag);
  }
  function dot(cx, cy) {
    group.append(svg("circle", {cx, cy, r: 2.8}));
  }
  function down(a, b) {
    return edge(a, b, `M${a.x} ${a.b}V${b.t}`);
  }
  function branch(a, b, text) {
    const start = a.x < b.x ? a.r : a.l;
    const line = edge(a, b, `M${start} ${a.y}H${b.x}V${b.y > a.y ? b.t : b.b}`);
    label(line, text, (start + b.x) / 2, a.y - 7);
  }

  const {samples, archive, na, manual, models, baseline, screen, usable,
    feasibility_execution: author, feasibility_reproduction: scratch, preparations: prep,
    reproductions: repro, executions: exec, blocked, original, replications, extended, remaining} = box;
  down(samples, archive);
  branch(archive, na, "No");
  const selection = (archive.b + Math.min(models.t, manual.t)) / 2;
  label(down(archive, models), "Yes", archive.x - 10, selection + 4, "end");
  edge(archive, manual, `M${archive.x} ${selection}H${manual.x}V${manual.t}`);
  dot(archive.x, selection);
  down(models, baseline);
  branch(baseline, na, "No");
  label(down(baseline, screen), "Yes", baseline.x + 10, (baseline.b + screen.t) / 2 + 4, "start");
  branch(screen, author, "Yes");
  branch(screen, scratch, "No");
  down(author, usable);
  const fallback = edge(usable, scratch, `M${usable.l} ${usable.y}H${scratch.r}`);
  label(fallback, "No", (usable.l + scratch.r) / 2, usable.y - 7);

  // Either route can use preparation or stop before or during a run.
  down(scratch, repro);
  label(down(usable, exec), "Yes", usable.x + 10, (usable.b + prep.t) / 2 + 4, "start");
  const y = (prep.b + Math.min(blocked.t, repro.t, exec.t)) / 2;
  for (const [check, run, side] of [[scratch, repro, "l"], [usable, exec, "r"]]) {
    edge(check, prep, `M${check.x} ${prep.y}H${prep[side]}`, true);
    edge(check, blocked, `M${check.x} ${y}H${(blocked[side] + blocked.x) / 2}V${blocked.t}`);
    dot(check.x, y);
    edge(run, blocked, `M${side === "l" ? run.r : run.l} ${run.y}H${blocked[side]}`);
    edge(run, original, `M${run.x} ${run.b}V${original.y}H${original[side]}`);
  }
  down(prep, blocked);
  down(original, replications);
  const split = (replications.b + extended.t) / 2;
  for (const outcome of [extended, remaining]) {
    edge(replications, outcome, `M${replications.x} ${replications.b}V${split}H${outcome.x}V${outcome.t}`);
  }
}

export function showFlowchart(totals) {
  const chart = document.getElementById("workflow-chart");
  const cards = document.getElementById("workflow-cards");
  const tools = document.querySelector(".flow-tools");
  const map = chart.querySelector(".flow-map");
  const nodes = {};
  const observer = new ResizeObserver(() => draw(map, nodes));
  observer.observe(map);
  for (const node of map.querySelectorAll("[data-node]")) {
    const id = node.dataset.node;
    nodes[id] = node;
    node.style.gridArea = id;
    observer.observe(node);
    const highlight = () => {
      for (const path of map.querySelectorAll(`[data-from="${id}"], [data-to="${id}"]`)) {
        path.classList.toggle("highlight", node.matches(":hover, :focus-within"));
      }
    };
    for (const event of ["pointerenter", "pointerleave", "focusin", "focusout"]) {
      node.addEventListener(event, highlight);
    }
  }
  for (const w of workflows) linkStage(nodes[w.id], w, totals.get(w.id));

  const buttons = tools.querySelectorAll("button");
  const hint = document.getElementById("flow-hint");
  const chartHint = hint.textContent;
  function show(id) {
    chart.hidden = id !== chart.id;
    cards.hidden = id !== cards.id;
    hint.textContent = chart.hidden ? "Each card links to the records and the skill used for that stage." : chartHint;
    for (const button of buttons) button.setAttribute("aria-pressed", button.getAttribute("aria-controls") === id);
  }
  for (const button of buttons) button.addEventListener("click", () => show(button.getAttribute("aria-controls")));
  tools.hidden = false;
  show(chart.id);
}
