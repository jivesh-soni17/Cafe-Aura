(() => {
  const state = {
    token: localStorage.getItem("cafe_admin_token") || "",
    apiBase: (localStorage.getItem("cafe_api_base") || "/api").replace(/\/+$/, ""),
    theme: localStorage.getItem("cafe_admin_theme") || "light",
    config: {
      cafe_name: "",
      cafe_tagline: "",
      currency_symbol: "",
      customer_ai_welcome: "",
      categories: [],
      order_statuses: [],
      admin_ai_prompts: [],
    },
    menuItems: [],
    orders: [],
  };

  const el = (id) => document.getElementById(id);
  const loginScreen = el("login-screen");
  const dashboardScreen = el("dashboard-screen");
  const loginForm = el("login-form");
  const loginError = el("login-error");
  const itemDialog = el("item-dialog");
  const itemForm = el("item-form");
  const toastEl = el("toast");

  function applyTheme(theme) {
    state.theme = theme;
    localStorage.setItem("cafe_admin_theme", theme);
    document.documentElement.setAttribute("data-theme", theme);
    const icon = theme === "dark" ? "☀️" : "🌙";
    if (el("theme-toggle-btn")) el("theme-toggle-btn").textContent = icon;
    if (el("login-theme-btn")) el("login-theme-btn").textContent = icon;
  }

  function showToast(msg) {
    toastEl.textContent = msg;
    toastEl.hidden = false;
    clearTimeout(showToast.timer);
    showToast.timer = setTimeout(() => { toastEl.hidden = true; }, 3200);
  }

  async function apiFetch(endpoint, options = {}) {
    const headers = { "Content-Type": "application/json", ...(options.headers || {}) };
    if (state.token) {
      headers.Authorization = `Bearer ${state.token}`;
    }
    const res = await fetch(`${state.apiBase}${endpoint}`, { ...options, headers });
    const data = await res.json();
    if (res.status === 401) {
      logout();
      throw new Error(data.message || "Session expired");
    }
    if (!res.ok || !data.status) {
      throw new Error(data.message || "Request failed");
    }
    return data;
  }

  function setAuthenticatedUI(isAuthed) {
    loginScreen.hidden = isAuthed;
    dashboardScreen.hidden = !isAuthed;
    el("api-status-label").textContent = `API: ${state.apiBase}`;
    el("settings-api-url").textContent = state.apiBase;
  }

  function logout() {
    state.token = "";
    localStorage.removeItem("cafe_admin_token");
    setAuthenticatedUI(false);
  }

  async function loadPublicConfig() {
    try {
      const cfgRes = await apiFetch("/app_config.php");
      if (cfgRes.data) {
        state.config = cfgRes.data;
        applyDynamicConfig();
      }
    } catch {
      // Ignore before login API base is verified
    }
  }

  function applyDynamicConfig() {
    const cafeName = state.config.cafe_name || "Cafe";
    document.title = `${cafeName} Admin Panel`;
    el("login-brand-badge").textContent = cafeName;
    el("topbar-brand-badge").textContent = cafeName;
    el("topbar-tagline").textContent = state.config.cafe_tagline || "Owner Control Center";

    // Fill Settings form live from API
    el("setting-cafe-name").value = state.config.cafe_name || "";
    el("setting-cafe-tagline").value = state.config.cafe_tagline || "";
    el("setting-currency").value = state.config.currency_symbol || "";
    el("setting-ai-welcome").value = state.config.customer_ai_welcome || "";

    const catNames = (state.config.categories || []).map((c) => c.name);
    const filterSelect = el("menu-category-filter");
    const prevFilter = filterSelect.value || "All";
    filterSelect.textContent = "";
    const allOpt = document.createElement("option");
    allOpt.value = "All";
    allOpt.textContent = "All Categories";
    filterSelect.appendChild(allOpt);

    const modalSelect = el("item-category");
    const prevModalCat = modalSelect.value;
    modalSelect.textContent = "";

    for (const name of catNames) {
      const opt1 = document.createElement("option");
      opt1.value = name;
      opt1.textContent = name;
      filterSelect.appendChild(opt1);

      const opt2 = document.createElement("option");
      opt2.value = name;
      opt2.textContent = name;
      modalSelect.appendChild(opt2);
    }
    if (catNames.includes(prevFilter)) filterSelect.value = prevFilter;
    if (catNames.includes(prevModalCat)) modalSelect.value = prevModalCat;

    const statusFilter = el("order-status-filter");
    const prevStatus = statusFilter.value || "All";
    statusFilter.textContent = "";
    const allStOpt = document.createElement("option");
    allStOpt.value = "All";
    allStOpt.textContent = "All Statuses";
    statusFilter.appendChild(allStOpt);
    for (const st of state.config.order_statuses || []) {
      const opt = document.createElement("option");
      opt.value = st;
      opt.textContent = st;
      statusFilter.appendChild(opt);
    }
    if ((state.config.order_statuses || []).includes(prevStatus)) {
      statusFilter.value = prevStatus;
    }

    const chipWrap = el("ai-prompt-chips");
    chipWrap.textContent = "";
    for (const item of state.config.admin_ai_prompts || []) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "chip-btn";
      btn.textContent = item.label;
      btn.addEventListener("click", () => askAdminAI(item.prompt));
      chipWrap.appendChild(btn);
    }
  }

  async function loadAll() {
    try {
      const [cfgRes, menuRes, ordersRes] = await Promise.all([
        apiFetch("/app_config.php"),
        apiFetch("/menu_list.php?include_unavailable=1"),
        apiFetch("/order_list.php"),
      ]);
      if (cfgRes.data) {
        state.config = cfgRes.data;
        applyDynamicConfig();
      }
      state.menuItems = menuRes.data || [];
      state.orders = ordersRes.data || [];
      renderKPIs();
      renderMenuTable();
      renderOrders();
    } catch (err) {
      showToast(err.message);
    }
  }

  function currency() {
    return state.config.currency_symbol || "";
  }

  function renderKPIs() {
    const total = state.menuItems.length;
    const avail = state.menuItems.filter((i) => i.is_available).length;
    const activeOrders = state.orders.filter(
      (o) => o.status === "Pending" || o.status === "Preparing" || o.status === "Out for Delivery"
    ).length;
    const revenue = state.orders
      .filter((o) => o.status !== "Cancelled")
      .reduce((sum, o) => sum + Number(o.total_amount || 0), 0);

    el("kpi-total-items").textContent = String(total);
    el("kpi-available-items").textContent = String(avail);
    el("kpi-active-orders").textContent = String(activeOrders);
    el("kpi-revenue").textContent = `${currency()}${revenue.toFixed(0)}`;
  }

  function resolveMediaUrl(rawUrl) {
    if (!rawUrl) return "";
    if (/^https?:\/\//i.test(rawUrl)) return rawUrl;
    if (rawUrl.startsWith("/")) {
      const apiOrigin = state.apiBase.replace(/\/api$/i, "");
      return `${apiOrigin}${rawUrl}`;
    }
    return rawUrl;
  }

  function renderMenuTable() {
    const tbody = el("menu-table-body");
    tbody.textContent = "";
    const q = el("menu-search").value.trim().toLowerCase();
    const cat = el("menu-category-filter").value;

    const filtered = state.menuItems.filter((item) => {
      if (cat !== "All" && item.category !== cat) return false;
      if (q && !item.name.toLowerCase().includes(q) && !item.description.toLowerCase().includes(q)) return false;
      return true;
    });

    if (filtered.length === 0) {
      const tr = document.createElement("tr");
      const td = document.createElement("td");
      td.colSpan = 7;
      td.className = "muted";
      td.textContent = "No menu items match the current filter.";
      tr.appendChild(td);
      tbody.appendChild(tr);
      return;
    }

    for (const item of filtered) {
      const tr = document.createElement("tr");

      const idTd = document.createElement("td");
      idTd.textContent = `#${item.id}`;

      const photoTd = document.createElement("td");
      if (item.image_url) {
        const img = document.createElement("img");
        img.className = "item-thumb";
        img.src = resolveMediaUrl(item.image_url);
        img.alt = item.name;
        photoTd.appendChild(img);
      } else {
        const ph = document.createElement("div");
        ph.className = "item-thumb-placeholder";
        ph.textContent = "☕";
        photoTd.appendChild(ph);
      }

      const nameTd = document.createElement("td");
      const strong = document.createElement("strong");
      strong.textContent = item.tag ? `${item.name} (${item.tag})` : item.name;
      nameTd.appendChild(strong);
      if (item.description) {
        const desc = document.createElement("div");
        desc.className = "muted";
        desc.style.fontSize = "0.82rem";
        desc.textContent = `${item.description} • ★${item.rating || 4.6} • ${item.prep_time_mins || 10}m`;
        nameTd.appendChild(desc);
      }

      const catTd = document.createElement("td");
      catTd.textContent = item.category;

      const priceTd = document.createElement("td");
      priceTd.textContent = `${currency()}${Number(item.price).toFixed(0)}`;

      const statusTd = document.createElement("td");
      const badge = document.createElement("span");
      badge.className = `badge ${item.is_available ? "badge-ok" : "badge-off"}`;
      badge.textContent = item.is_available ? "Available" : "Unavailable";
      statusTd.appendChild(badge);

      const actTd = document.createElement("td");
      actTd.className = "actions-cell";

      const editBtn = document.createElement("button");
      editBtn.type = "button";
      editBtn.className = "btn btn-secondary btn-sm";
      editBtn.textContent = "Edit";
      editBtn.addEventListener("click", () => openItemDialog(item));

      const toggleBtn = document.createElement("button");
      toggleBtn.type = "button";
      toggleBtn.className = "btn btn-secondary btn-sm";
      toggleBtn.textContent = item.is_available ? "Disable" : "Enable";
      toggleBtn.addEventListener("click", () => toggleAvailability(item));

      const delBtn = document.createElement("button");
      delBtn.type = "button";
      delBtn.className = "btn btn-danger btn-sm";
      delBtn.textContent = "Delete";
      delBtn.addEventListener("click", () => deleteItem(item));

      actTd.append(editBtn, toggleBtn, delBtn);
      tr.append(idTd, photoTd, nameTd, catTd, priceTd, statusTd, actTd);
      tbody.appendChild(tr);
    }
  }

  function renderOrders() {
    const container = el("orders-list");
    container.textContent = "";
    const filter = el("order-status-filter").value;
    const filtered = state.orders.filter((o) => filter === "All" || o.status === filter);

    if (filtered.length === 0) {
      const empty = document.createElement("p");
      empty.className = "muted";
      empty.textContent = "No orders found.";
      container.appendChild(empty);
      return;
    }

    const statuses = state.config.order_statuses || [];
    for (const order of filtered) {
      const card = document.createElement("article");
      card.className = "card order-card";

      const head = document.createElement("div");
      head.className = "order-head";
      const title = document.createElement("strong");
      title.textContent = `Order #${order.id} — ${order.customer_name}`;
      const badge = document.createElement("span");
      badge.className = `badge ${order.status === "Completed" ? "badge-ok" : order.status === "Cancelled" ? "badge-off" : "badge-warn"}`;
      badge.textContent = order.status;
      head.append(title, badge);

      const meta = document.createElement("div");
      meta.className = "muted";
      meta.style.fontSize = "0.85rem";
      const payLabel = order.payment_method ? `${order.payment_status} (${order.payment_method})` : (order.payment_status || "Pending");
      meta.textContent = `Total: ${currency()}${Number(order.total_amount).toFixed(0)} • ${payLabel} • ${order.delivery_address || "Counter Pickup"}`;

      const list = document.createElement("ul");
      list.className = "order-items-list";
      for (const line of order.items || []) {
        const li = document.createElement("li");
        li.textContent = `${line.quantity}x ${line.name} (${currency()}${Number(line.line_total).toFixed(0)})`;
        list.appendChild(li);
      }

      const select = document.createElement("select");
      for (const st of statuses) {
        const opt = document.createElement("option");
        opt.value = st;
        opt.textContent = st;
        if (st === order.status) opt.selected = true;
        select.appendChild(opt);
      }
      select.addEventListener("change", async () => {
        try {
          await apiFetch("/order_status.php", {
            method: "POST",
            body: JSON.stringify({ id: order.id, status: select.value }),
          });
          showToast(`Order #${order.id} marked ${select.value}`);
          await loadAll();
        } catch (err) {
          showToast(err.message);
        }
      });

      card.append(head, meta, list);
      if (order.notes) {
        const note = document.createElement("div");
        note.className = "muted";
        note.style.fontSize = "0.85rem";
        note.textContent = `Notes: ${order.notes}`;
        card.appendChild(note);
      }
      if (order.status === "Cancelled" && order.cancel_reason) {
        const reasonEl = document.createElement("div");
        reasonEl.className = "error-text";
        reasonEl.style.fontSize = "0.85rem";
        reasonEl.textContent = `Cancel Reason: ${order.cancel_reason}`;
        card.appendChild(reasonEl);
      }

      const controlsRow = document.createElement("div");
      controlsRow.style.display = "flex";
      controlsRow.style.gap = "8px";
      controlsRow.style.alignItems = "center";
      select.style.flex = "1";
      controlsRow.appendChild(select);

      if (order.status !== "Completed" && order.status !== "Cancelled") {
        const cancelBtn = document.createElement("button");
        cancelBtn.type = "button";
        cancelBtn.className = "btn btn-danger btn-sm";
        cancelBtn.textContent = "Cancel Order";
        cancelBtn.addEventListener("click", async () => {
          const reason = prompt(`Reason to cancel Order #${order.id}:`, "Cancelled by cafe");
          if (reason === null) return;
          try {
            await apiFetch("/cancel_order.php", {
              method: "POST",
              body: JSON.stringify({ order_id: order.id, reason: reason.trim() || "Cancelled by cafe" }),
            });
            showToast(`Order #${order.id} cancelled`);
            await loadAll();
          } catch (err) {
            showToast(err.message);
          }
        });
        controlsRow.appendChild(cancelBtn);
      }

      card.appendChild(controlsRow);
      container.appendChild(card);
    }
  }

  function updatePreviewImage(rawUrl) {
    const preview = el("item-image-preview");
    const resolved = resolveMediaUrl(rawUrl);
    if (resolved) {
      preview.src = resolved;
      preview.hidden = false;
    } else {
      preview.removeAttribute("src");
      preview.hidden = true;
    }
  }

  function openItemDialog(item = null) {
    const firstCat = (state.config.categories[0] && state.config.categories[0].name) || "";
    el("item-dialog-title").textContent = item ? `Edit Item #${item.id}` : "Add Menu Item";
    el("item-id").value = item ? String(item.id) : "";
    el("item-name").value = item ? item.name : "";
    el("item-price").value = item ? String(item.price) : "";
    el("item-original-price").value = item && item.original_price ? String(item.original_price) : "";
    el("item-category").value = item ? item.category : firstCat;
    el("item-prep-time").value = item ? String(item.prep_time_mins || 10) : "10";
    el("item-tag").value = item ? item.tag || "" : "";
    el("item-rating").value = item ? String(item.rating || 4.7) : "4.7";
    el("item-veg").checked = item ? Boolean(item.is_veg) : true;
    el("item-description").value = item ? item.description || "" : "";
    el("item-image-url").value = item ? item.image_url || "" : "";
    el("item-image-file").value = "";
    updatePreviewImage(item ? item.image_url || "" : "");
    el("item-available").checked = item ? Boolean(item.is_available) : true;
    itemDialog.showModal();
  }

  async function toggleAvailability(item) {
    try {
      await apiFetch("/menu_update.php", {
        method: "POST",
        body: JSON.stringify({ id: item.id, is_available: !item.is_available }),
      });
      showToast(`${item.name} is now ${!item.is_available ? "Available" : "Unavailable"}`);
      await loadAll();
    } catch (err) {
      showToast(err.message);
    }
  }

  async function deleteItem(item) {
    if (!confirm(`Remove "${item.name}"? (Items in past orders will be safely disabled instead of deleted.)`)) {
      return;
    }
    try {
      const res = await apiFetch("/menu_delete.php", {
        method: "POST",
        body: JSON.stringify({ id: item.id, hard_delete: true }),
      });
      showToast(res.message);
      await loadAll();
    } catch (err) {
      showToast(err.message);
    }
  }

  function appendChatBubble(role, text) {
    const history = el("ai-chat-history");
    const div = document.createElement("div");
    div.className = `chat-bubble ${role === "user" ? "chat-user" : "chat-ai"}`;
    div.textContent = text;
    history.appendChild(div);
    history.scrollTop = history.scrollHeight;
  }

  async function askAdminAI(message) {
    appendChatBubble("user", message);
    try {
      const res = await apiFetch("/ai_chat.php", {
        method: "POST",
        body: JSON.stringify({ message, mode: "admin" }),
      });
      appendChatBubble("ai", res.data.reply);
    } catch (err) {
      appendChatBubble("ai", `Error: ${err.message}`);
    }
  }

  // Event wiring
  loginForm.addEventListener("submit", async (e) => {
    e.preventDefault();
    loginError.hidden = true;
    state.apiBase = el("api-base-input").value.trim().replace(/\/+$/, "");
    localStorage.setItem("cafe_api_base", state.apiBase);
    try {
      const res = await apiFetch("/login.php", {
        method: "POST",
        body: JSON.stringify({
          username: el("login-username").value.trim(),
          password: el("login-password").value,
        }),
      });
      state.token = res.data.token;
      localStorage.setItem("cafe_admin_token", state.token);
      setAuthenticatedUI(true);
      await loadAll();
    } catch (err) {
      loginError.textContent = err.message;
      loginError.hidden = false;
    }
  });

  document.querySelectorAll(".tab-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll(".tab-btn").forEach((b) => b.classList.remove("active"));
      document.querySelectorAll(".tab-panel").forEach((p) => { p.hidden = true; p.classList.remove("active"); });
      btn.classList.add("active");
      const panel = el(`tab-${btn.dataset.tab}`);
      panel.hidden = false;
      panel.classList.add("active");
    });
  });

  el("theme-toggle-btn").addEventListener("click", () => applyTheme(state.theme === "dark" ? "light" : "dark"));
  el("login-theme-btn").addEventListener("click", () => applyTheme(state.theme === "dark" ? "light" : "dark"));
  el("logout-btn").addEventListener("click", logout);
  el("refresh-all-btn").addEventListener("click", loadAll);
  el("menu-search").addEventListener("input", renderMenuTable);
  el("menu-category-filter").addEventListener("change", renderMenuTable);
  el("order-status-filter").addEventListener("change", renderOrders);
  el("open-add-modal-btn").addEventListener("click", () => openItemDialog(null));
  el("close-item-dialog").addEventListener("click", () => itemDialog.close());
  el("cancel-item-btn").addEventListener("click", () => itemDialog.close());

  el("item-image-url").addEventListener("input", (e) => {
    updatePreviewImage(e.target.value.trim());
  });

  el("item-image-file").addEventListener("change", (e) => {
    const file = e.target.files && e.target.files[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = async () => {
      try {
        showToast("Uploading photo...");
        const res = await apiFetch("/upload_image.php", {
          method: "POST",
          body: JSON.stringify({ filename: file.name, data_base64: reader.result }),
        });
        el("item-image-url").value = res.data.image_url;
        updatePreviewImage(res.data.image_url);
        showToast("Photo uploaded! Click Save Item to apply.");
      } catch (err) {
        showToast(err.message);
      }
    };
    reader.readAsDataURL(file);
  });

  el("add-category-btn").addEventListener("click", async () => {
    const name = prompt("Enter new category name:");
    if (!name || !name.trim()) return;
    try {
      await apiFetch("/category_add.php", {
        method: "POST",
        body: JSON.stringify({ name: name.trim() }),
      });
      showToast(`Category "${name.trim()}" added`);
      await loadAll();
    } catch (err) {
      showToast(err.message);
    }
  });

  itemForm.addEventListener("submit", async (e) => {
    e.preventDefault();
    const id = el("item-id").value;
    const origPriceRaw = el("item-original-price").value.trim();
    const payload = {
      name: el("item-name").value.trim(),
      price: Number(el("item-price").value),
      original_price: origPriceRaw ? Number(origPriceRaw) : null,
      category: el("item-category").value,
      prep_time_mins: Number(el("item-prep-time").value || 10),
      tag: el("item-tag").value.trim(),
      rating: Number(el("item-rating").value || 4.7),
      is_veg: el("item-veg").checked,
      description: el("item-description").value.trim(),
      image_url: el("item-image-url").value.trim(),
      is_available: el("item-available").checked,
    };
    try {
      if (id) {
        await apiFetch("/menu_update.php", { method: "POST", body: JSON.stringify({ id: Number(id), ...payload }) });
        showToast("Menu item updated");
      } else {
        await apiFetch("/menu_add.php", { method: "POST", body: JSON.stringify(payload) });
        showToast("Menu item added");
      }
      itemDialog.close();
      await loadAll();
    } catch (err) {
      showToast(err.message);
    }
  });

  el("settings-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      await apiFetch("/settings_update.php", {
        method: "POST",
        body: JSON.stringify({
          cafe_name: el("setting-cafe-name").value.trim(),
          cafe_tagline: el("setting-cafe-tagline").value.trim(),
          currency_symbol: el("setting-currency").value.trim(),
          customer_ai_welcome: el("setting-ai-welcome").value.trim(),
        }),
      });
      showToast("Live app branding & settings updated!");
      await loadAll();
    } catch (err) {
      showToast(err.message);
    }
  });

  el("ai-chat-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const input = el("ai-chat-input");
    const msg = input.value.trim();
    if (!msg) return;
    input.value = "";
    await askAdminAI(msg);
  });

  // Boot
  applyTheme(state.theme);
  el("api-base-input").value = state.apiBase;
  loadPublicConfig();
  if (state.token) {
    setAuthenticatedUI(true);
    loadAll();
  } else {
    setAuthenticatedUI(false);
  }
})();
