(() => {
  /* =========================================================
     1. LIVING ASCII TERMINAL-WAVE HERO CANVAS (Midjourney vibe)
     ========================================================= */
  const asciiCanvas = document.getElementById("ascii-canvas");
  if (asciiCanvas) {
    const ctx = asciiCanvas.getContext("2d");
    const tokens = [
      "LISTEN 127.0.0.1:3000 ",
      "claude waiting: permission ",
      "agent idle 3d ",
      "node pid:4821 648MB ",
      "git://feat/stripe-v2 ",
      "vite :5173 apps/web ",
      "docker postgres:5432 ",
      "expo metro :8081 ",
      "redis:6379 28MB ",
      "worktree/orbit-checkout ",
      "phys_footprint 1.74GB ",
      "minio :9000 s3-local ",
      "mailpit :8025 smtp ",
      "libproc PROC_PIDVNODE ",
      "TCP *:3000 (LISTEN) ",
      "0.0.0.0:5432->5432/tcp ",
    ];

    let cols = 0;
    let rows = 0;
    let dpr = 1;
    let cellW = 9.5;
    let cellH = 16;
    let charGrid = [];

    function resizeAscii() {
      const rect = asciiCanvas.getBoundingClientRect();
      dpr = Math.min(window.devicePixelRatio || 1, 2);
      asciiCanvas.width = Math.max(1, Math.floor(rect.width * dpr));
      asciiCanvas.height = Math.max(1, Math.floor(rect.height * dpr));
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

      cellW = rect.width < 640 ? 8.5 : 9.6;
      cellH = rect.width < 640 ? 15 : 16.5;
      cols = Math.ceil(rect.width / cellW) + 2;
      rows = Math.ceil(rect.height / cellH) + 2;

      charGrid = [];
      for (let r = 0; r < rows; r++) {
        let line = "";
        let seed = (r * 7) % tokens.length;
        while (line.length < cols + 24) {
          line += tokens[seed % tokens.length];
          seed += 3;
        }
        charGrid.push(line);
      }
    }

    const prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    let startTime = performance.now();

    function drawAsciiFrame(now) {
      const t = prefersReducedMotion ? 0 : (now - startTime) * 0.00055;
      const w = asciiCanvas.width / dpr;
      const h = asciiCanvas.height / dpr;

      ctx.clearRect(0, 0, w, h);
      ctx.font = `500 ${cellH - 4}px "JetBrains Mono", ui-monospace, Menlo, monospace`;
      ctx.textBaseline = "middle";

      const cx = w * 0.5;
      const cy = h * 0.48;
      const maxR = Math.hypot(cx, cy);

      for (let r = 0; r < rows; r++) {
        const yNorm = r / Math.max(1, rows - 1);
        const y = r * cellH;
        const line = charGrid[r] || "";
        const rowShift = Math.floor(t * (r % 2 === 0 ? 5 : -3.5) + r * 2) % 24;

        for (let c = 0; c < cols; c++) {
          const xNorm = c / Math.max(1, cols - 1);

          // Organic curved topographic field (like a flowing network wave / terminal map)
          const wave1 = Math.sin(xNorm * 5.2 + t * 1.3 + Math.cos(yNorm * 3.8 - t * 0.7) * 1.4);
          const wave2 = Math.cos((xNorm - 0.5) * 4.4 - (yNorm - 0.5) * 4.8 + t * 0.9);
          const ridge = (wave1 * 0.58 + wave2 * 0.42);

          // Only draw characters along flowing bands so negative space breathes like Midjourney's ASCII globe
          if (ridge < -0.18) continue;

          // Subtle curved perspective warp
          const dx = c * cellW - cx;
          const dy = y - cy;
          const dist = Math.hypot(dx, dy) / maxR;
          const curveY = y + Math.sin(xNorm * Math.PI) * (yNorm - 0.5) * 26;

          // Gently dim right behind center wordmark & pill dock for crisp contrast
          const inCenterBox = Math.abs(dx) < Math.min(280, w * 0.34) && Math.abs(dy) < 92;
          const centerDim = inCenterBox ? 0.34 : 1.0;

          const intensity = Math.min(1, (ridge + 0.18) / 1.18);
          const edgeFade = Math.max(0.08, 1 - dist * 0.72);
          const alpha = (0.14 + intensity * 0.58) * edgeFade * centerDim;

          // Deep terminal cobalt blue -> crisp cyan highlights on ridge crests
          if (intensity > 0.80) {
            ctx.fillStyle = `rgba(116, 188, 255, ${(alpha * 1.15).toFixed(3)})`;
          } else if (intensity > 0.48) {
            ctx.fillStyle = `rgba(74, 134, 212, ${alpha.toFixed(3)})`;
          } else {
            ctx.fillStyle = `rgba(42, 82, 148, ${(alpha * 0.85).toFixed(3)})`;
          }

          const charIdx = (c + rowShift + line.length) % line.length;
          const ch = line[charIdx];
          if (ch && ch !== " ") {
            ctx.fillText(ch, c * cellW, curveY);
          }
        }
      }

      if (!prefersReducedMotion) {
        requestAnimationFrame(drawAsciiFrame);
      }
    }

    resizeAscii();
    window.addEventListener("resize", resizeAscii);
    requestAnimationFrame(drawAsciiFrame);
  }

  /* =========================================================
     2. INTERACTIVE DEVPORTS MENU BAR DEMO
     ========================================================= */
  const INITIAL_SERVICES = [
    {
      id: "web",
      group: "orbit-checkout",
      branch: "feat/stripe-v2",
      name: "web",
      sub: "Vite · apps/web",
      role: "FE",
      ports: [5173],
      mem: 262,
      cpu: 1.2,
      isDocker: false,
    },
    {
      id: "api",
      group: "orbit-checkout",
      branch: "feat/stripe-v2",
      name: "api",
      sub: "Node · API server",
      role: "BE",
      ports: [3000],
      mem: 648,
      cpu: 2.8,
      isDocker: false,
    },
    {
      id: "mobile",
      group: "orbit-checkout",
      branch: "feat/stripe-v2",
      name: "mobile",
      sub: "Expo · Metro bundler",
      role: "APP",
      ports: [8081],
      mem: 194,
      cpu: 0.9,
      isDocker: false,
    },
    {
      id: "postgres",
      group: null,
      branch: null,
      name: "postgres",
      sub: "orbit · postgres:16-alpine",
      role: "DB",
      ports: [5432],
      mem: 312,
      cpu: 1.4,
      isDocker: true,
    },
    {
      id: "minio",
      group: null,
      branch: null,
      name: "minio",
      sub: "orbit · minio/minio:latest",
      role: "SVC",
      ports: [9000],
      mem: 198,
      cpu: 1.1,
      isDocker: true,
    },
    {
      id: "redis",
      group: null,
      branch: null,
      name: "redis",
      sub: "orbit · redis:7-alpine",
      role: "DB",
      ports: [6379],
      mem: 28,
      cpu: 0.2,
      isDocker: true,
    },
    {
      id: "mailpit",
      group: null,
      branch: null,
      name: "mailpit",
      sub: "orbit · mailpit:latest",
      role: "SVC",
      ports: [8025],
      mem: 18,
      cpu: 0.1,
      isDocker: true,
    },
  ];

  // status: waiting | busy | idle | running
  const INITIAL_AGENTS = [
    { id: "a1", group: "orbit-checkout", branch: "feat/stripe-v2", tint: "violet", name: "Wire up Stripe webhooks", status: "waiting", age: "2m", mem: 212 },
    { id: "a2", group: "orbit-checkout", branch: "feat/stripe-v2", tint: "violet", name: "Fix flaky checkout tests", status: "busy", age: "6m", mem: 184 },
    { id: "a3", group: "orbit-mobile", branch: "main", tint: "sky", name: "Upgrade Expo SDK", status: "idle", age: "3d", mem: 148 },
    { id: "a4", group: "orbit-mobile", branch: "main", tint: "sky", name: "Dark mode polish", status: "idle", age: "4d", mem: 131 },
    { id: "a5", group: "docs-site", branch: "main", tint: "emerald", name: "Codex", status: "running", age: "", mem: 96 },
  ];

  const INITIAL_DISK = [
    { id: "d1", group: "orbit-checkout", tint: "violet", name: "frontend", branch: "feat/stripe-v2", badge: "Active", caches: [["node_modules", 3480], [".next", 612]] },
    { id: "d2", group: "orbit-search", tint: "amber", name: "frontend", branch: "feat/search", badge: "45d old", caches: [["node_modules", 5890], ["ios/Pods", 1340]] },
    { id: "d3", group: "orbit-search", tint: "amber", name: "backend", branch: "feat/search", badge: "Merged", caches: [["node_modules", 1290]] },
    { id: "d4", group: "orbit-mobile", tint: "sky", name: "", branch: "main", badge: "", caches: [["node_modules", 2210], ["ios/Pods", 1480]] },
  ];

  const AGENT_STATUS = {
    waiting: "Needs you: permission prompt",
    busy: "Working",
    running: "Running",
    idle: "",
  };

  const ROLE_COLOR = {
    FE: "#4dccff",
    BE: "#3de6a3",
    APP: "#b68cff",
    DB: "#f5b942",
    SVC: "#33e0f5",
  };

  let services = INITIAL_SERVICES.map((s) => ({ ...s }));
  let agents = INITIAL_AGENTS.map((a) => ({ ...a }));
  let disk = INITIAL_DISK.map((d) => ({ ...d }));
  let confirmClean = false;
  let confirmTimer = null;
  let activeTab = "all";
  let query = "";
  let toastTimer = null;

  const history = [];
  for (let i = 0; i < 24; i++) {
    const wave = Math.sin(i * 0.35) * 30 + i * 2.2;
    history.push({
      apps: 1030 + wave * 0.65,
      docker: 540 + Math.cos(i * 0.25) * 16,
    });
  }

  const el = {
    mbCount: document.getElementById("demo-mb-count"),
    mbMem: document.getElementById("demo-mb-mem"),
    count: document.getElementById("demo-port-count"),
    totalMem: document.getElementById("demo-total-mem"),
    cpuPill: document.getElementById("demo-cpu-pill"),
    appsMem: document.getElementById("demo-apps-mem"),
    dockerMem: document.getElementById("demo-docker-mem"),
    peakLabel: document.getElementById("demo-peak"),
    sparkArea: document.getElementById("spark-area"),
    sparkTotal: document.getElementById("spark-total"),
    sparkApps: document.getElementById("spark-apps"),
    sparkDot: document.getElementById("spark-dot"),
    consumers: document.getElementById("demo-consumers"),
    agentsRoot: document.getElementById("demo-agents-root"),
    memCard: document.getElementById("demo-mem-card"),
    mbBadge: document.getElementById("demo-mb-badge"),
    tabBadge: document.getElementById("demo-tab-badge"),
    listRoot: document.getElementById("demo-list-root"),
    searchWrap: document.getElementById("demo-search-wrap"),
    searchInput: document.getElementById("demo-search"),
    searchBtn: document.getElementById("demo-search-toggle"),
    resetBtn: document.getElementById("demo-reset-btn"),
    toast: document.getElementById("demo-toast"),
  };

  function fmtMem(mb) {
    if (mb >= 1024) return `${(mb / 1024).toFixed(2)} GB`;
    if (mb >= 100) return `${Math.round(mb)} MB`;
    return `${mb.toFixed(1)} MB`;
  }

  function fmtCompact(mb) {
    if (mb >= 1024) return `${(mb / 1024).toFixed(1)}G`;
    return `${Math.round(mb)}M`;
  }

  function showToast(msg) {
    if (!el.toast) return;
    el.toast.textContent = msg;
    el.toast.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.toast.classList.remove("show"), 1900);
  }

  function renderSparkline() {
    if (!el.sparkTotal) return;
    const W = 340;
    const H = 52;
    const peaks = history.map((h) => h.apps + h.docker);
    const maxVal = Math.max(256, Math.max(...peaks) * 1.24);
    el.peakLabel.textContent = `Peak ${fmtMem(maxVal)}`;

    const ptsTotal = history.map((h, i) => [
      (i / (history.length - 1)) * (W - 8) + 4,
      H - ((h.apps + h.docker) / maxVal) * (H - 8) - 4,
    ]);
    const ptsApps = history.map((h, i) => [
      (i / (history.length - 1)) * (W - 8) + 4,
      H - (h.apps / maxVal) * (H - 8) - 4,
    ]);

    const pathFrom = (pts) =>
      pts.map((p, i) => `${i === 0 ? "M" : "L"}${p[0].toFixed(1)},${p[1].toFixed(1)}`).join(" ");

    const totalD = pathFrom(ptsTotal);
    const areaD = `${totalD} L${ptsTotal[ptsTotal.length - 1][0].toFixed(1)},${H} L${ptsTotal[0][0].toFixed(1)},${H} Z`;
    el.sparkTotal.setAttribute("d", totalD);
    el.sparkArea.setAttribute("d", areaD);
    el.sparkApps.setAttribute("d", pathFrom(ptsApps));

    const last = ptsTotal[ptsTotal.length - 1];
    el.sparkDot.setAttribute("cx", last[0].toFixed(1));
    el.sparkDot.setAttribute("cy", last[1].toFixed(1));
  }

  const groupBy = (items) => {
    const map = new Map();
    items.forEach((i) => map.set(i.group, [...(map.get(i.group) || []), i]));
    return [...map.entries()];
  };
  const includesQuery = (...fields) => {
    const q = query.trim().toLowerCase();
    return !q || fields.some((f) => f && f.toLowerCase().includes(q));
  };
  const diskMB = (d) => d.caches.reduce((sum, c) => sum + c[1], 0);
  const emptyCard = (text) => `<div class="pop-card demo-empty">${text}</div>`;

  function agentCards(list) {
    return groupBy(list)
      .map(
        ([group, items]) => `
        <div class="pop-card proj-card">
          <div class="group-head">
            <span style="color:var(--${items[0].tint})" aria-hidden="true">⎇</span>
            <span class="group-name">${group}</span>
            <span class="group-branch">${items[0].branch}</span>
          </div>
          <div class="svc-list">${items
            .map(
              (a) => `
            <div class="svc-row agent-row is-${a.status}">
              <span class="agent-dot" aria-hidden="true"></span>
              <button class="agent-main" data-focus="${a.id}" type="button">
                <span class="svc-name">${a.name}</span>
                ${AGENT_STATUS[a.status] ? `<span class="agent-status">${AGENT_STATUS[a.status]}</span>` : ""}
              </button>
              <span class="agent-age">${a.age}</span>
              <div class="svc-right">
                <span class="svc-mem">${fmtMem(a.mem)}</span>
                <div class="svc-actions">
                  <button class="mini-act stop" data-stop-agent="${a.id}" title="Stop agent" aria-label="Stop ${a.name}" type="button">✕</button>
                </div>
              </div>
            </div>`
            )
            .join("")}</div>
        </div>`
      )
      .join("");
  }

  function renderAgents() {
    const waiting = agents.filter((a) => a.status === "waiting").length;
    [el.mbBadge, el.tabBadge].forEach((b) => {
      b.textContent = String(waiting);
      b.hidden = waiting === 0;
    });

    const matching = agents.filter((a) => includesQuery(a.name, a.group, a.branch));
    if (activeTab === "agents") {
      const count = (status, label, color) => {
        const n = agents.filter((a) => a.status === status).length;
        return `<span class="agent-count"><strong style="color:${n ? color : "rgba(255,255,255,0.46)"}">${n}</strong> ${label}</span>`;
      };
      el.agentsRoot.innerHTML =
        `<div class="pop-card agent-summary">
          ${count("waiting", agents.filter((a) => a.status === "waiting").length === 1 ? "needs you" : "need you", "var(--amber)")}
          ${count("busy", "working", "var(--emerald)")}
          ${count("idle", "idle", "var(--slate)")}
          <strong class="agent-total">${fmtMem(agents.reduce((sum, a) => sum + a.mem, 0))}</strong>
        </div>` + (agentCards(matching) || emptyCard("No matching agents."));
    } else if (activeTab === "all") {
      const active = matching.filter((a) => a.status === "waiting" || a.status === "busy");
      el.agentsRoot.innerHTML = active.length
        ? `<div class="pop-sec-head"><span class="micro-label">Active Agents</span><span class="micro-label">${active.length}</span></div>${agentCards(active)}`
        : "";
    } else {
      el.agentsRoot.innerHTML = "";
    }
  }

  function renderDisk() {
    const total = disk.reduce((sum, d) => sum + diskMB(d), 0);
    const inactive = disk.filter((d) => d.badge !== "Active").reduce((sum, d) => sum + diskMB(d), 0);
    const badgeClass = (b) => (b === "Active" ? "emerald" : b === "Merged" ? "cyan" : "amber");
    const cards = groupBy(disk.filter((d) => includesQuery(d.group, d.name, d.branch)))
      .map(
        ([group, items]) => `
        <div class="pop-card proj-card">
          <div class="group-head">
            <span style="color:var(--${items[0].tint})" aria-hidden="true">⎇</span>
            <span class="group-name">${group}</span>
            <strong class="group-total">${items.length > 1 ? fmtMem(items.reduce((sum, d) => sum + diskMB(d), 0)) : ""}</strong>
          </div>
          ${items
            .map(
              (d) => `
            <div class="disk-row">
              <div class="disk-line">
                ${d.name ? `<span class="svc-name">${d.name}</span>` : ""}
                <span class="group-branch">${d.branch}</span>
                ${d.badge ? `<span class="disk-badge" style="--c:var(--${badgeClass(d.badge)})">${d.badge}</span>` : ""}
                <span class="disk-size">${d.caches.length ? fmtMem(diskMB(d)) : "No caches"}</span>
              </div>
              <div class="port-chips">${d.caches
                .map(([n, mb]) => `<button class="port-chip" data-trash="${d.id}" data-cache="${n}" title="Move to Trash" type="button">${n} <strong>${fmtMem(mb)}</strong></button>`)
                .join("")}</div>
            </div>`
            )
            .join("")}
        </div>`
      )
      .join("");

    el.listRoot.innerHTML = `
      <div class="pop-card disk-summary">
        <div>
          <div class="micro-label">Reclaimable Disk</div>
          <div class="mem-big">${fmtMem(total)}</div>
        </div>
        <button class="clean-btn" id="demo-clean" type="button" ${inactive ? "" : "disabled"}>${
          confirmClean ? `Move ${fmtMem(inactive)} to Trash?` : "Clean Inactive"
        }</button>
      </div>${cards || emptyCard("No matching projects.")}`;
  }

  function setConfirmClean(on) {
    confirmClean = on;
    clearTimeout(confirmTimer);
    if (on) {
      confirmTimer = setTimeout(() => {
        confirmClean = false;
        if (activeTab === "disk") renderDisk();
      }, 4000);
    }
  }

  function renderDemo() {
    if (!el.listRoot) return;
    renderAgents();
    el.memCard.hidden = activeTab === "agents" || activeTab === "disk";
    const appsMB = services.filter((s) => !s.isDocker).reduce((sum, s) => sum + s.mem, 0);
    const dockerMB = services.filter((s) => s.isDocker).reduce((sum, s) => sum + s.mem, 0);
    const totalMB = appsMB + dockerMB;
    const totalCPU = services.reduce((sum, s) => sum + s.cpu, 0);
    const portCount = services.reduce((sum, s) => sum + s.ports.length, 0);

    if (el.mbCount) el.mbCount.textContent = String(portCount);
    if (el.mbMem) el.mbMem.textContent = fmtCompact(totalMB);
    el.count.textContent = `${portCount} ${portCount === 1 ? "port" : "ports"}`;
    el.totalMem.textContent = fmtMem(totalMB);
    el.cpuPill.textContent = `CPU ${totalCPU.toFixed(1)}%`;
    el.appsMem.textContent = fmtMem(appsMB);
    el.dockerMem.textContent = fmtMem(dockerMB);

    const top = [...services].sort((a, b) => b.mem - a.mem).slice(0, 4);
    const maxConsumer = Math.max(1, top[0]?.mem || 1);
    el.consumers.innerHTML = top
      .map((s) => {
        const pct = Math.max(6, (s.mem / maxConsumer) * 100);
        const share = totalMB > 0 ? Math.round((s.mem / totalMB) * 100) : 0;
        const c = ROLE_COLOR[s.role] || "#4dccff";
        return `
          <div class="consumer-row">
            <span class="dot" style="background:${c};box-shadow:0 0 6px ${c}80"></span>
            <span class="consumer-name">${s.name}</span>
            <div class="bar-track"><div class="bar-fill" style="width:${pct.toFixed(1)}%;background:${c}"></div></div>
            <span class="num">${fmtMem(s.mem)}</span>
            <span class="num muted">${share}%</span>
          </div>
        `;
      })
      .join("");

    if (activeTab === "agents") {
      el.listRoot.innerHTML = "";
      return;
    }
    if (activeTab === "disk") {
      renderDisk();
      return;
    }

    const q = query.trim().toLowerCase();
    const matches = (s) => {
      if (!q) return true;
      return (
        s.name.toLowerCase().includes(q) ||
        s.sub.toLowerCase().includes(q) ||
        (s.group && s.group.toLowerCase().includes(q)) ||
        (s.branch && s.branch.toLowerCase().includes(q)) ||
        s.ports.some((p) => String(p).includes(q))
      );
    };

    const projectSvcs = activeTab === "docker" ? [] : services.filter((s) => !s.isDocker && matches(s));
    const dockerSvcs = activeTab === "projects" ? [] : services.filter((s) => s.isDocker && matches(s));

    const rowHTML = (s) => `
      <div class="svc-row" data-id="${s.id}">
        <span class="role-badge role-${s.role}">${s.role}</span>
        <div class="svc-info">
          <div class="svc-name">${s.name}</div>
          <div class="svc-sub">${s.sub}</div>
        </div>
        <div class="port-chips">
          ${s.ports.map((p) => `<button class="port-chip" data-port="${p}" type="button">:${p}</button>`).join("")}
        </div>
        <div class="svc-right">
          <span class="svc-mem">${fmtMem(s.mem)}</span>
          <div class="svc-actions">
            <button class="mini-act copy" data-port="${s.ports[0]}" title="Copy URL" type="button">⧉</button>
            <button class="mini-act stop" data-stop="${s.id}" title="${s.isDocker ? "Stop container" : "Stop process"}" type="button">✕</button>
          </div>
        </div>
      </div>
    `;

    let html = "";
    if (projectSvcs.length > 0) {
      const grpMem = projectSvcs.reduce((sum, s) => sum + s.mem, 0);
      html += `
        <div class="pop-sec-head">
          <span class="micro-label">Projects &amp; Worktrees</span>
          <span class="micro-label">${projectSvcs.length}</span>
        </div>
        <div class="pop-card proj-card">
          <div class="proj-head">
            <div>
              <div class="proj-name">
                <span style="color:var(--violet)">⎇</span>
                <span>orbit-checkout</span>
              </div>
              <div class="branch-pill"><span class="dot" style="background:var(--violet);width:4.5px;height:4.5px"></span>feat/stripe-v2</div>
            </div>
            <span class="svc-mem" style="color:rgba(255,255,255,0.68)">${fmtMem(grpMem)}</span>
          </div>
          <div class="svc-list">${projectSvcs.map(rowHTML).join("")}</div>
        </div>
      `;
    }

    if (dockerSvcs.length > 0) {
      html += `
        <div class="pop-sec-head">
          <span class="micro-label">Docker &amp; Dev Services</span>
          <span class="micro-label">${dockerSvcs.length}</span>
        </div>
        <div class="pop-card proj-card">
          <div class="svc-list">${dockerSvcs.map(rowHTML).join("")}</div>
        </div>
      `;
    }

    if (!html) {
      html = emptyCard("No matching services running.");
    }

    el.listRoot.innerHTML = html;
    renderSparkline();
  }

  if (el.agentsRoot) {
    el.agentsRoot.addEventListener("click", (e) => {
      const stop = e.target.closest("[data-stop-agent]");
      const target = agents.find((a) => a.id === (stop || e.target.closest("[data-focus]"))?.getAttribute(stop ? "data-stop-agent" : "data-focus"));
      if (!target) return;
      if (!stop) {
        showToast("Opens the app this agent runs in");
      } else if (target.status !== "idle" && !e.altKey) {
        showToast("Not idle: ⌥-click to stop it anyway");
      } else {
        agents = agents.filter((a) => a !== target);
        showToast(`Stopped ${target.name}`);
        renderDemo();
      }
    });
  }

  if (el.listRoot) {
    el.listRoot.addEventListener("click", (e) => {
      const trash = e.target.closest("[data-trash]");
      if (trash) {
        const item = disk.find((d) => d.id === trash.getAttribute("data-trash"));
        const name = trash.getAttribute("data-cache");
        item.caches = item.caches.filter((c) => c[0] !== name);
        setConfirmClean(false);
        showToast(`Moved ${name} to Trash`);
        renderDemo();
        return;
      }
      if (e.target.closest("#demo-clean")) {
        if (confirmClean) {
          const freed = disk.filter((d) => d.badge !== "Active").reduce((sum, d) => sum + diskMB(d), 0);
          disk = disk.map((d) => (d.badge === "Active" ? d : { ...d, caches: [] }));
          setConfirmClean(false);
          showToast(`Moved ${fmtMem(freed)} to Trash`);
        } else {
          setConfirmClean(true);
        }
        renderDemo();
        return;
      }
      const portBtn = e.target.closest("[data-port]");
      if (portBtn) {
        showToast(`Copied http://localhost:${portBtn.getAttribute("data-port")}`);
        return;
      }
      const stopBtn = e.target.closest("[data-stop]");
      if (stopBtn) {
        const id = stopBtn.getAttribute("data-stop");
        const target = services.find((s) => s.id === id);
        services = services.filter((s) => s.id !== id);
        if (target) showToast(`Stopped ${target.name}`);
        const appsMB = services.filter((s) => !s.isDocker).reduce((sum, s) => sum + s.mem, 0);
        const dockerMB = services.filter((s) => s.isDocker).reduce((sum, s) => sum + s.mem, 0);
        history.push({ apps: appsMB, docker: dockerMB });
        if (history.length > 28) history.shift();
        renderDemo();
      }
    });
  }

  document.querySelectorAll(".seg-tab").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll(".seg-tab").forEach((b) => {
        b.classList.toggle("active", b === btn);
        b.setAttribute("aria-pressed", String(b === btn));
      });
      setConfirmClean(false);
      activeTab = btn.getAttribute("data-tab") || "all";
      renderDemo();
    });
  });

  if (el.searchBtn && el.searchWrap && el.searchInput) {
    el.searchBtn.addEventListener("click", () => {
      const open = el.searchWrap.classList.toggle("open");
      el.searchBtn.classList.toggle("active", open);
      if (open) {
        el.searchInput.focus();
      } else {
        query = "";
        el.searchInput.value = "";
        renderDemo();
      }
    });
    el.searchInput.addEventListener("input", (e) => {
      query = e.target.value;
      renderDemo();
    });
  }

  if (el.resetBtn) {
    el.resetBtn.addEventListener("click", () => {
      services = INITIAL_SERVICES.map((s) => ({ ...s }));
      agents = INITIAL_AGENTS.map((a) => ({ ...a }));
      disk = INITIAL_DISK.map((d) => ({ ...d }));
      setConfirmClean(false);
      showToast("Demo restored");
      renderDemo();
    });
  }

  // Hidden until the number is big enough to mean something
  fetch("/api/installs")
    .then((r) => (r.ok ? r.json() : Promise.reject(new Error(`Install count: ${r.status}`))))
    .then(({ installs }) => {
      if (installs < 100) return;
      const tag = document.getElementById("install-count");
      tag.textContent = `installed on ${installs.toLocaleString("en-US")} Macs`;
      tag.hidden = false;
    })
    .catch(() => {});

  renderDemo();
  setInterval(() => {
    services.forEach((s) => {
      const delta = (Math.random() - 0.48) * (s.mem > 200 ? 12 : 3);
      s.mem = Math.max(12, s.mem + delta);
      s.cpu = Math.max(0.1, Math.min(18, s.cpu + (Math.random() - 0.5) * 0.6));
    });
    const appsMB = services.filter((s) => !s.isDocker).reduce((sum, s) => sum + s.mem, 0);
    const dockerMB = services.filter((s) => s.isDocker).reduce((sum, s) => sum + s.mem, 0);
    history.push({ apps: appsMB, docker: dockerMB });
    if (history.length > 28) history.shift();
    // Agents and Disk show nothing that ticks, so leave them alone while someone is using them
    if (activeTab !== "agents" && activeTab !== "disk") renderDemo();
  }, 2000);
})();
