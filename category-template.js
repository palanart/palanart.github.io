function escapeCategoryHtml(value) {
  return String(value || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function renderCategoryCityTools(currentCity, title, targetId) {
  const box = document.getElementById(targetId);
  if (!box || document.getElementById("category-city-tools")) return;

  const cities = MarketplaceStore.getCities ? MarketplaceStore.getCities() : [];
  const currentPage = location.pathname.split("/").pop() || "index.html";
  const cityLinks = cities.map(function (city) {
    const active = currentCity && city.toLowerCase() === currentCity.toLowerCase();
    return '<a class="mini-chip' + (active ? ' is-active' : '') + '" href="' + currentPage + '?city=' + encodeURIComponent(city) + '">' + escapeCategoryHtml(city) + '</a>';
  }).join("");

  const tools = document.createElement("div");
  tools.id = "category-city-tools";
  tools.className = "category-city-tools";
  tools.innerHTML = '' +
    '<div class="category-city-head">' +
      '<div><strong>Город</strong><span>Выберите город, чтобы увидеть подходящих исполнителей.</span></div>' +
      '<a class="ghost-btn" href="' + currentPage + '">Все города</a>' +
    '</div>' +
    '<form class="category-city-search" id="category-city-search">' +
      '<input name="city" type="text" list="category-city-options" placeholder="Например, Чебоксары" value="' + escapeCategoryHtml(currentCity || "") + '" aria-label="Город для категории ' + escapeCategoryHtml(title) + '">' +
      '<button class="primary-btn" type="submit">Показать</button>' +
    '</form>' +
    '<datalist id="category-city-options">' + cities.map(function (city) { return '<option value="' + escapeCategoryHtml(city) + '"></option>'; }).join("") + '</datalist>' +
    '<div class="category-city-list">' + cityLinks + '</div>';

  box.parentNode.insertBefore(tools, box);
  document.getElementById("category-city-search").addEventListener("submit", function (event) {
    event.preventDefault();
    const city = String(new FormData(event.currentTarget).get("city") || "").trim();
    location.href = city ? currentPage + "?city=" + encodeURIComponent(city) : currentPage;
  });
}

function renderCategoryCard(profile) {
  const rating = MarketplaceStore.getProfileRating(profile.id);
  const photo = profile.media && profile.media.photo ? profile.media.photo : "";
  const formats = Array.isArray(profile.eventFormats) ? profile.eventFormats : [];
  const categories = Array.isArray(profile.categories) ? profile.categories : [profile.role || ""];
  return '' +
    '<article class="card">' +
      '<div class="card-top">' +
        '<img class="avatar" src="' + escapeCategoryHtml(photo) + '" alt="' + escapeCategoryHtml(profile.name) + '" loading="lazy">' +
        '<div>' +
          '<div class="badge-row">' +
            '<span class="badge accent">' + escapeCategoryHtml(MarketplaceStore.categoryLabel(categories[0])) + '</span>' +
            (profile.vip ? '<span class="badge gold">VIP</span>' : (profile.featured ? '<span class="badge gold">Витрина</span>' : '')) +
          '</div>' +
          '<h3>' + escapeCategoryHtml(profile.name) + '</h3>' +
          '<div class="muted">' + escapeCategoryHtml(profile.title || profile.tagline || "") + '</div>' +
        '</div>' +
      '</div>' +
      '<div class="price">от ' + Number(profile.priceFrom || 0).toLocaleString("ru-RU") + ' ₽</div>' +
      '<div class="muted">' + escapeCategoryHtml(profile.city) + ' · рейтинг ' + rating.average.toFixed(1) + ' · отзывов ' + rating.count + '</div>' +
      '<div>' + escapeCategoryHtml(profile.tagline || profile.description || "") + '</div>' +
      '<div class="skills">' + formats.slice(0, 3).map(function (item) { return '<span class="skill">' + escapeCategoryHtml(item) + '</span>'; }).join("") + '</div>' +
      '<div class="card-actions">' +
        '<a class="primary-btn" href="zayavka.html?profile=' + encodeURIComponent(profile.id) + '">Оставить заявку</a>' +
        '<a class="ghost-btn" href="zayavka.html?profile=' + encodeURIComponent(profile.id) + '&mode=chat">Открыть чат</a>' +
        '<a class="ghost-btn" href="index.html#catalog">На витрину</a>' +
      '</div>' +
    '</article>';
}

function renderCategoryPage(categoryId, title, description, targetId) {
  const box = document.getElementById(targetId);
  const params = new URLSearchParams(location.search);
  const city = (params.get("city") || "").trim();
  let allProfiles = MarketplaceStore.getProfiles({ category: categoryId });
  if (city) {
    allProfiles = allProfiles.filter(function (profile) {
      return String(profile.city || "").toLowerCase() === city.toLowerCase();
    });
  }

  renderCategoryCityTools(city, title, targetId);

  document.getElementById("page-title").textContent = city ? (title + " — " + city) : title;
  document.getElementById("page-description").textContent = city
    ? ("Исполнители категории «" + title.toLowerCase() + "» в городе " + city + ".")
    : description;

  // Панель фильтров: поиск по имени, максимальная цена, сортировка.
  const panel = document.createElement("div");
  panel.className = "category-filter-panel";
  panel.style.cssText = "display:flex;flex-wrap:wrap;gap:10px;align-items:flex-end;margin:14px 0 4px;";
  panel.innerHTML = '' +
    '<label style="flex:1 1 220px;font-size:0.85rem;">Поиск по имени' +
      '<input id="cat-search" type="search" placeholder="Например, Анна" style="width:100%;margin-top:4px;padding:9px 12px;border:1px solid #d8c9a8;border-radius:10px;background:#fffdf7;">' +
    '</label>' +
    '<label style="flex:0 1 160px;font-size:0.85rem;">Цена до, ₽' +
      '<input id="cat-price" type="number" min="0" step="1000" placeholder="Без лимита" style="width:100%;margin-top:4px;padding:9px 12px;border:1px solid #d8c9a8;border-radius:10px;background:#fffdf7;">' +
    '</label>' +
    '<label style="flex:0 1 190px;font-size:0.85rem;">Сортировка' +
      '<select id="cat-sort" style="width:100%;margin-top:4px;padding:9px 12px;border:1px solid #d8c9a8;border-radius:10px;background:#fffdf7;">' +
        '<option value="rating">По рейтингу</option>' +
        '<option value="price-asc">Сначала дешевле</option>' +
        '<option value="price-desc">Сначала дороже</option>' +
        '<option value="name">По имени (А–Я)</option>' +
      '</select>' +
    '</label>';
  box.parentNode.insertBefore(panel, box);

  function applyFilters() {
    const q = (document.getElementById("cat-search").value || "").trim().toLowerCase();
    const maxPrice = document.getElementById("cat-price").value;
    const sort = document.getElementById("cat-sort").value;
    let list = allProfiles.slice();
    if (q) {
      list = list.filter(function (p) {
        return String(p.name || "").toLowerCase().indexOf(q) !== -1 ||
               String(p.title || "").toLowerCase().indexOf(q) !== -1;
      });
    }
    if (maxPrice !== "" && maxPrice !== null && !isNaN(Number(maxPrice))) {
      const limit = Number(maxPrice);
      list = list.filter(function (p) {
        const price = Number(p.priceFrom || 0);
        return price <= limit;
      });
    }
    list.sort(function (a, b) {
      if (sort === "price-asc") return Number(a.priceFrom || 0) - Number(b.priceFrom || 0);
      if (sort === "price-desc") return Number(b.priceFrom || 0) - Number(a.priceFrom || 0);
      if (sort === "name") return String(a.name || "").localeCompare(String(b.name || ""), "ru");
      const ra = MarketplaceStore.getProfileRating(a.id);
      const rb = MarketplaceStore.getProfileRating(b.id);
      return (rb.average * 100 + rb.count) - (ra.average * 100 + ra.count);
    });
    return list;
  }

  function renderList() {
    const list = applyFilters();
    if (!list.length) {
      box.innerHTML = '<div class="empty">По заданным фильтрам исполнители не найдены. Измените запрос, цену или город.</div>';
      return;
    }
    box.innerHTML = list.map(renderCategoryCard).join("");
  }

  ["cat-search", "cat-price", "cat-sort"].forEach(function (id) {
    document.getElementById(id).addEventListener("input", renderList);
    document.getElementById(id).addEventListener("change", renderList);
  });

  renderList();
}
