import {count, element as el, loadText} from "./ui.js";

const legacyLabels = {
  local_available: "Available locally",
  public_acquisition_required: "Public acquisition required",
  access_blocked: "Access blocked",
  undetermined: "Undetermined",
  no_observed_data_required: "No observed data required",
  unclassified: "Outside classification",
};
const titles = {cited: "Citation-selected papers", jar: "JAR papers"};
const percent = new Intl.NumberFormat("en-US", {style: "percent", maximumFractionDigits: 1});

function showProjectTotals(project) {
  const card = document.getElementById("project-run-summary");
  const executed = project?.executed_papers;
  if (!card || !Number.isSafeInteger(executed) || executed < 0) return;
  card.replaceChildren(
    el("p", "stat-heading", el("strong", "", count(executed)), executed === 1 ? " successful execution" : " successful executions"),
    el("p", "", "Each paper counts once when at least one required analysis succeeds for the original period."));
}

function cohortTable(id, data, contract) {
  const title = titles[id];
  const legacy = Object.hasOwn(data.classes, "local_available");
  const labels = legacy ? legacyLabels : {...contract.x_class_labels, unclassified: "Outside classification"};
  const heading = legacy ? "Data availability (previous classification)" : "Feasibility";
  const executed = Object.values(data.classes).reduce((n, row) => n + row.executed, 0);
  const rate = data.total ? " · " + percent.format(executed / data.total) : "";
  const caption = el("figcaption", "", el("h3", "", title),
    el("p", "cohort-total", el("strong", "", count(executed)), " of ", count(data.total), " executed", rate));
  const head = el("tr");
  for (const text of [heading, "Executed", "Unexecuted"]) {
    const th = el("th", "", text);
    th.scope = "col";
    head.append(th);
  }
  const body = el("tbody");
  for (const [key, label] of Object.entries(labels)) {
    const counts = data.classes[key];
    if (key === "unclassified" && !counts.executed && !counts.unexecuted) continue;
    const name = el("th", "", label);
    name.scope = "row";
    if (key === "unclassified") {
      const {unassessed, no_baseline} = data.unclassified_reasons;
      const reasons = [unassessed && count(unassessed) + " unassessed",
        no_baseline && count(no_baseline) + " without an eligible baseline"].filter(Boolean);
      name.append(el("small", "", reasons.join(" · ")));
    }
    const row = el("tr", "", name, el("td", "", count(counts.executed)), el("td", "", count(counts.unexecuted)));
    row.dataset.category = key;
    body.append(row);
  }
  const table = el("table", "cohort-table", el("thead", "", head), body);
  table.setAttribute("aria-label", title + " by " + heading.toLowerCase() + " and execution");
  const note = id === "cited"
    ? "Each executed paper ran independently reconstructed code for the original period."
    : "A JAR paper counts as executed when a required analysis succeeds using author code or newly written code with data from the paper’s supplements.";
  const figure = el("figure", "cohort-summary", caption, table, el("p", "cohort-note", note));
  figure.dataset.cohort = id;
  return figure;
}

export async function showCohortProgress() {
  const container = document.getElementById("cohort-tables");
  let stats;
  try {
    stats = JSON.parse(await loadText("site/progress.json"));
    showProjectTotals(stats.project);
    const updated = document.getElementById("progress-updated");
    const date = new Date(stats.updated_at);
    if (stats.updated_at && Number.isFinite(date.getTime())) {
      updated.dateTime = stats.updated_at;
      const format = new Intl.DateTimeFormat("en-GB", {day: "numeric", month: "short", year: "numeric",
        hour: "2-digit", minute: "2-digit", timeZone: "UTC", timeZoneName: "short"});
      updated.textContent = "Last updated " + format.format(date);
      updated.hidden = false;
    }
  } catch {
    container.replaceChildren(el("p", "muted", "The cohort counts could not be loaded."));
    return;
  }

  // The headline uses the snapshot alone. Load class labels only when the tables are opened.
  const details = container.closest("details");
  async function renderTables() {
    if (!details.open) return;
    details.removeEventListener("toggle", renderTables);
    try {
      const contract = JSON.parse(await loadText("skills/check-replication-feasibility/references/feasibility_classification.schema.json"));
      container.replaceChildren(...Object.keys(titles).map(id => cohortTable(id, stats[id], contract)));
    } catch {
      container.replaceChildren(el("p", "muted", "The cohort counts could not be loaded."));
    }
  }
  if (details.open) return renderTables();
  details.addEventListener("toggle", renderTables);
}
