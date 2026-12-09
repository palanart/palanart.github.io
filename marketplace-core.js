(function () {
  const DB_KEY = "palan_marketplace_db_v7";
  const LEGACY_DB_KEYS = ["palan_marketplace_db_v2"];
  const SESSION_KEY = "palan_marketplace_session_v3";
  var CLOUD_SESSION_EPOCH = 0;

  // Категории по утверждённому списку проекта (ТЗ, блок IV) + существующие категории,
  // которые уже используются в опубликованных карточках (согласованные условия сохраняются).
  const CATEGORY_OPTIONS = [
    { id: "host", label: "Ведущие", group: "Сцена и шоу" },
    { id: "dj", label: "DJ", group: "Сцена и шоу" },
    { id: "musician", label: "Музыканты", group: "Сцена и шоу" },
    { id: "singer", label: "Певцы", group: "Сцена и шоу" },
    { id: "band", label: "Группы", group: "Сцена и шоу" },
    { id: "dance", label: "Танцевальные коллективы", group: "Сцена и шоу" },
    { id: "performer", label: "Артисты", group: "Сцена и шоу" },
    { id: "animator", label: "Аниматоры", group: "Детские и family" },
    { id: "photographer", label: "Фотографы", group: "Продакшн" },
    { id: "videographer", label: "Видеографы", group: "Продакшн" },
    { id: "decorator", label: "Декораторы", group: "Декор и продюсирование" },
    { id: "planner", label: "Организаторы мероприятий", group: "Декор и продюсирование" },
    { id: "catering", label: "Кейтеринг", group: "Сервис" },
    { id: "other", label: "Другие специалисты праздничной индустрии", group: "Сервис" }
  ];

  const CITY_OPTIONS = [
    "Чебоксары",
    "Новочебоксарск",
    "Йошкар-Ола",
    "Саранск",
    "Казань",
    "Нижний Новгород",
    "Ульяновск",
    "Киров",
    "Ижевск",
    "Набережные Челны",
    "Уфа",
    "Самара",
    "Тольятти",
    "Пенза",
    "Саратов",
    "Волгоград",
    "Пермь",
    "Екатеринбург",
    "Оренбург",
    "Москва",
    "Санкт-Петербург",
    "Ярославль",
    "Владимир",
    "Рязань",
    "Тула",
    "Воронеж",
    "Ростов-на-Дону",
    "Краснодар",
    "Сочи",
    "Новосибирск",
    "Красноярск",
    "Омск",
    "Тюмень"
  ];

  function mergeCityOptions(savedCities, hiddenCities) {
    const seen = {};
    const result = [];
    function add(city) {
      const value = String(city || "").trim();
      const key = value.toLowerCase();
      if (!value || seen[key]) return;
      seen[key] = true;
      result.push(value);
    }
    const hidden = {};
    (Array.isArray(hiddenCities) ? hiddenCities : []).forEach(function (city) {
      hidden[String(city || "").trim().toLowerCase()] = true;
    });
    CITY_OPTIONS.forEach(function (city) { if (!hidden[city.toLowerCase()]) add(city); });
    (Array.isArray(savedCities) ? savedCities : []).forEach(function (city) { if (!hidden[String(city || "").trim().toLowerCase()]) add(city); });
    return result;
  }

  function normalizeDictionaries(dictionaries) {
    const source = dictionaries || {};
    return Object.assign({ categories: CATEGORY_OPTIONS, plans: PLAN_OPTIONS }, source, {
      categories: Array.isArray(source.categories) && source.categories.length ? source.categories : CATEGORY_OPTIONS,
      plans: Array.isArray(source.plans) && source.plans.length ? source.plans : PLAN_OPTIONS,
      cities: mergeCityOptions(source.cities, source.hiddenCities)
    });
  }

  const PLAN_OPTIONS = [
        { id: "basic", label: "Старт", categoriesLimit: 2, featured: false, featuredReviews: 0 },
        { id: "pro", label: "Про", categoriesLimit: 6, featured: false, featuredReviews: 2 },
        { id: "featured", label: "Витрина", categoriesLimit: 12, featured: true, featuredReviews: 4 }
  ];

  const DEFAULT_FAQ = [
    { q: "Какой депозит нужен?", a: "Обычно 20-30% после согласования деталей." },
    { q: "Работаете ли вы за городом?", a: "Да, с учетом радиуса выезда и транспортных расходов." }
  ];

  function createSeed() {
    const now = new Date().toISOString();
    const profiles = [
      {
        id: "profile-olga-osipova",
        role: "host",
        categories: ["host", "musician"],
        planId: "basic",
        featured: true,
        vip: true,
        verified: false,
        hidden: false,
        status: "approved",
        name: "Ольга Осипова",
        title: "Ведущая • чувашская эстрадная певица • выступления на мероприятиях",
        city: "Чебоксары",
        region: "Чувашская Республика",
        travelRadiusKm: 0,
        tagline: "Живой вокал для праздников, концертов и событий",
        description: "Чувашская эстрадная певица Ольга Осипова — исполнительница и автор песен. В 2025 году песня «Пӗлӗт, пӗлӗт» заняла 1-е место в хит-параде «Музыка караване» среди 500 песен. По данным Chuvash.org, Ольга пишет песни, поёт на шести языках и снималась в фильме «Юха».",
        workStyle: "Вокальная программа и сценическое выступление. Формат и продолжительность программы согласуются под конкретное мероприятие.",
        eventFormats: ["Концерты", "Праздники", "Корпоративы", "Частные мероприятия"],
        serviceFeatures: ["Ведение мероприятий", "Живой вокал", "Авторский репертуар", "Чувашская эстрада", "Индивидуальная программа"],
        languages: ["Чувашский", "Русский"],
        priceFrom: 5000,
        packages: [
          {
            name: "Вокальное выступление",
            duration: "1 час",
            price: 5000,
            description: "Стоимость от 5 000 ₽ за час. Итоговая цена зависит от формата события."
          }
        ],
        addOns: [],
        availability: [],
        faq: [
          { q: "Как узнать, свободна ли дата?", a: "Отправьте заявку через Palanart — дату и формат мероприятия можно согласовать отдельно." },
          { q: "Можно ли заказать выступление на частное мероприятие?", a: "Да, программа подбирается под формат конкретного события." }
        ],
        policies: {
          deposit: "По договорённости.",
          cancellation: "Условия отмены согласуются при подтверждении заказа.",
          technical: "Технические условия зависят от площадки и формата программы."
        },
        media: {
          photo: "assets/olga-osipova-portrait.jpg",
          gallery: [
            { id: "olga-red", src: "assets/olga-osipova-red.jpg", caption: "Сценическое выступление в красном образе" },
            { id: "olga-green", src: "assets/olga-osipova-green.jpg", caption: "Концертное выступление" },
            { id: "olga-white", src: "assets/olga-osipova-white.jpg", caption: "Выступление в национальном образе" }
          ],
          video: [],
          audio: []
        },
        socials: {
          rutube: "https://rutube.ru/channel/62515471/",
          appleMusic: "https://music.apple.com/us/artist/%D0%BE%D0%BB%D1%8C%D0%B3%D0%B0-%D0%BE%D1%81%D0%B8%D0%BF%D0%BE%D0%B2%D0%B0/1756093267"
        },
        contact: {
          phone: "+7 909 304-94-40",
          email: "olga.fire@bk.ru",
          telegram: "https://t.me/olga_palan_official"
        },
        stats: {
          profileViews: 0,
          leadCount: 0,
          quoteCount: 0,
          bookingCount: 0,
          responseRate: 0,
          avgTicket: 0
        }
      },
      {
        id: "profile-alexander-yashkov",
        role: "host",
        categories: ["host"],
        planId: "basic",
        featured: false,
        vip: false,
        verified: true,
        hidden: false,
        status: "approved",
        name: "Александр Яшков",
        title: "Ведущий • шоумен • свадьбы, юбилеи, корпоративы",
        city: "Чебоксары",
        region: "Чувашская Республика",
        travelRadiusKm: 0,
        tagline: "Современное ведение с лёгкой импровизацией",
        description: "Александр Яшков — ведущий и шоумен из Чебоксар. Работает на свадьбах, юбилеях, корпоративах и днях рождения. В свадебной сфере с 2020 года; делает акцент на живом общении с гостями, импровизации и комфортной атмосфере.",
        workStyle: "Подготовка программы под конкретное событие, работа с гостями и лёгкая импровизация по ходу праздника.",
        eventFormats: ["Свадьбы", "Юбилеи", "Корпоративы", "Дни рождения", "Выездные церемонии"],
        serviceFeatures: ["Ведение мероприятий", "Импровизация", "Подготовка программы", "Выездная церемония"],
        languages: ["Русский"],
        priceFrom: 5000,
        packages: [
          {
            name: "Ведение мероприятия",
            duration: "1 час",
            price: 5000,
            description: "Стоимость от 5 000 ₽ за час. Итоговая цена зависит от формата, даты и продолжительности мероприятия."
          }
        ],
        addOns: [],
        availability: [],
        faq: [
          { q: "Какие мероприятия проводит Александр?", a: "Свадьбы, юбилеи, корпоративы, дни рождения и выездные церемонии." },
          { q: "Как уточнить свободную дату?", a: "Отправьте заявку через Palanart или напишите Александру в Telegram." }
        ],
        policies: {
          deposit: "По договорённости.",
          cancellation: "Условия согласуются при подтверждении даты.",
          technical: "Технические условия зависят от площадки и формата мероприятия."
        },
        media: {
          photo: "assets/alexander-yashkov.jpg",
          gallery: [
            { id: "alex-yashkov-event-1", src: "assets/alexander-yashkov-1.jpg", caption: "Работа ведущего на мероприятии" },
            { id: "alex-yashkov-event-2", src: "assets/alexander-yashkov-2.jpg", caption: "Свадебное мероприятие" },
            { id: "alex-yashkov-event-3", src: "assets/alexander-yashkov-3.jpg", caption: "Свадебная программа" }
          ],
          video: [],
          audio: []
        },
        socials: {
          website: "https://bogatyr21-wedding.ru/",
          rutube: "https://rutube.ru/channel/5760878/"
        },
        contact: {
          phone: "",
          email: "",
          telegram: "https://t.me/bogatyr_21"
        },
        stats: {
          profileViews: 0,
          leadCount: 0,
          quoteCount: 0,
          bookingCount: 0,
          responseRate: 0,
          avgTicket: 0
        }
      }
    ];

    return {
      meta: {
        project: "Palanart",
        updatedAt: now,
        schemaVersion: 6
      },
      settings: {
        commissionsEnabled: false,
        moderationMode: "auto",
        defaultDepositPercent: 30,
        leadResponseHours: 2
      },
      dictionaries: normalizeDictionaries(),
      admins: [],
      users: [],
      artists: [],
      partners: [],
      profiles: profiles,
      leads: [],
      quotes: [],
      deals: [],
      chats: [],
      boardPosts: [],
      reviews: [],
      tickets: [],
      documents: [],
      releases: [],
      royaltyReports: [],
      payoutRequests: [],
      ledgerEntries: [],
      studioServices: [
        { id: "studio-rec", name: "Студийная запись", category: "studio", priceFrom: 2500, duration: "1 час", description: "Запись вокала и инструментов с инженером студии." },
        { id: "studio-mix", name: "Сведение трека", category: "production", priceFrom: 12000, duration: "за релиз", description: "Сведение и базовая подготовка трека к выпуску." },
        { id: "studio-master", name: "Мастеринг", category: "production", priceFrom: 5000, duration: "за трек", description: "Финальная подготовка мастер-версии под релиз." }
      ],
      studioBookings: [],
      apiConnections: [],
      notifications: []
    };
  }

  function clone(value) {
    return JSON.parse(JSON.stringify(value));
  }

  function newId(prefix) {
    return prefix + "-" + Date.now() + "-" + Math.random().toString(36).slice(2, 8);
  }

  function categoryLabel(id) {
    const item = CATEGORY_OPTIONS.find(function (entry) {
      return entry.id === id;
    });
    return item ? item.label : id;
  }

  function roleLabel(role) {
    return categoryLabel(role || "host");
  }

  function getPlan(planId) {
    return PLAN_OPTIONS.find(function (item) {
      return item.id === planId;
    }) || PLAN_OPTIONS[0];
  }

  function normalizeArray(value) {
    if (Array.isArray(value)) return value.filter(Boolean);
    if (typeof value === "string") {
      return value.split(",").map(function (item) {
        return item.trim();
      }).filter(Boolean);
    }
    return [];
  }

  function numeric(value, fallback) {
    const parsed = Number(value);
    return Number.isFinite(parsed) ? parsed : (fallback || 0);
  }

  function average(values) {
    const list = values.filter(function (item) {
      return Number.isFinite(item);
    });
    if (!list.length) return 0;
    return list.reduce(function (sum, item) { return sum + item; }, 0) / list.length;
  }

  function normalizeReview(review) {
    review.criteria = review.criteria || { communication: review.rating || 5, punctuality: review.rating || 5, quality: review.rating || 5, value: review.rating || 5 };
    review.rating = Number(review.rating || average(Object.keys(review.criteria).map(function (key) { return Number(review.criteria[key] || 0); })) || 5);
    review.featured = Boolean(review.featured);
    return review;
  }

  function normalizeMediaEntry(entry, kind, index) {
    if (!entry) return null;
    if (typeof entry === "string") {
      return {
        id: kind + "-" + index,
        src: entry.trim(),
        caption: "",
        poster: ""
      };
    }
    return {
      id: (entry.id || (kind + "-" + index)).trim(),
      src: (entry.src || "").trim(),
      caption: (entry.caption || "").trim(),
      poster: (entry.poster || "").trim()
    };
  }

  function normalizeProfile(profile) {
    const result = Object.assign({}, profile || {});
    result.role = result.role || (Array.isArray(result.categories) && result.categories[0]) || "host";
    result.categories = normalizeArray(result.categories);
    if (!result.categories.length) result.categories = [result.role];
    result.planId = result.planId || "basic";
    result.featured = Boolean(result.featured || getPlan(result.planId).featured);
    result.vip = Boolean(result.vip);
    result.verified = Boolean(result.verified);
    result.hidden = Boolean(result.hidden);
    result.status = result.status || "pending";
    result.name = (result.name || "").trim();
    result.title = (result.title || result.subtitle || "").trim();
    result.city = (result.city || "").trim();
    result.region = (result.region || result.city || "").trim();
    result.travelRadiusKm = numeric(result.travelRadiusKm, 50);
    result.tagline = (result.tagline || result.subtitle || "").trim();
    result.description = (result.description || "").trim();
    result.workStyle = (result.workStyle || "").trim();
    result.eventFormats = normalizeArray(result.eventFormats);
    result.serviceFeatures = normalizeArray(result.serviceFeatures);
    result.languages = normalizeArray(result.languages);
    result.priceFrom = numeric(result.priceFrom, 0);
    result.packages = Array.isArray(result.packages) ? result.packages : [];
    result.addOns = Array.isArray(result.addOns) ? result.addOns : [];
    result.availability = Array.isArray(result.availability) ? result.availability : [];
    result.faq = Array.isArray(result.faq) && result.faq.length ? result.faq : clone(DEFAULT_FAQ);
    result.policies = result.policies || {
      deposit: "Депозит по договоренности.",
      cancellation: "Условия отмены согласуются до бронирования.",
      technical: "Технический райдер по запросу."
    };
    result.media = result.media || {};
    result.media.photo = (result.media.photo || result.photo || "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 600 600'><defs><linearGradient id='g' x1='0' x2='1' y1='0' y2='1'><stop stop-color='%23ff8a5b'/><stop offset='1' stop-color='%235dd1c2'/></linearGradient></defs><rect width='600' height='600' rx='120' fill='%230d1626'/><circle cx='300' cy='220' r='96' fill='url(%23g)' opacity='0.95'/><path d='M150 470c32-88 112-138 150-138s118 50 150 138' fill='url(%23g)' opacity='0.95'/></svg>").trim();
    result.media.gallery = (Array.isArray(result.media.gallery) ? result.media.gallery : []).map(function (entry, index) { return normalizeMediaEntry(entry, "gallery", index); }).filter(Boolean).filter(function (entry) { return entry.src; });
    result.media.video = (Array.isArray(result.media.video) ? result.media.video : []).map(function (entry, index) { return normalizeMediaEntry(entry, "video", index); }).filter(Boolean).filter(function (entry) { return entry.src; });
    result.media.audio = (Array.isArray(result.media.audio) ? result.media.audio : []).map(function (entry, index) { return normalizeMediaEntry(entry, "audio", index); }).filter(Boolean).filter(function (entry) { return entry.src; });
    result.socials = result.socials || {};
    result.contact = result.contact || {};
    result.contact.phone = (result.contact.phone || result.phone || "").trim();
    result.contact.email = (result.contact.email || result.email || "").trim().toLowerCase();
    result.contact.telegram = (result.contact.telegram || result.telegram || "").trim();
    result.stats = Object.assign({
      profileViews: 0,
      leadCount: 0,
      quoteCount: 0,
      bookingCount: 0,
      responseRate: 0,
      avgTicket: 0
    }, result.stats || {});
    return result;
  }

  function normalizeUser(user) {
    const result = Object.assign({}, user || {});
    result.name = (result.name || "").trim();
    result.email = (result.email || "").trim().toLowerCase();
    result.phone = (result.phone || "").trim();
    result.city = (result.city || "").trim();
    result.savedProfiles = normalizeArray(result.savedProfiles);
    result.compareProfiles = normalizeArray(result.compareProfiles);
    return result;
  }

  function getLegacyDb() {
    for (let index = 0; index < LEGACY_DB_KEYS.length; index += 1) {
      const raw = localStorage.getItem(LEGACY_DB_KEYS[index]);
      if (!raw) continue;
      try {
        return JSON.parse(raw);
      } catch (error) {
        return null;
      }
    }
    return null;
  }

  function migrateLegacyDb(legacy) {
    const migrated = createSeed();
    if (!legacy) return migrated;
    migrated.users = Array.isArray(legacy.users) ? legacy.users.map(normalizeUser) : migrated.users;
    migrated.artists = Array.isArray(legacy.artists) ? legacy.artists.map(function (artist) {
      return Object.assign({
        socials: {},
        telegram: "",
        profileId: null
      }, artist);
    }) : migrated.artists;
    migrated.profiles = Array.isArray(legacy.profiles) && legacy.profiles.length ? legacy.profiles.map(function (profile) {
      return normalizeProfile({
        id: profile.id,
        artistId: profile.artistId || null,
        ownerName: profile.name,
        role: profile.role,
        categories: profile.categories || [profile.role],
        planId: profile.featured ? "featured" : "basic",
        featured: profile.featured,
        verified: profile.verified,
        hidden: profile.hidden,
        status: profile.status,
        name: profile.name,
        title: profile.title || profile.subtitle,
        city: profile.city,
        region: profile.region || profile.city,
        travelRadiusKm: profile.travelRadiusKm || 50,
        tagline: profile.tagline || profile.subtitle,
        description: profile.description,
        workStyle: profile.workStyle || "",
        eventFormats: profile.eventFormats || [],
        serviceFeatures: profile.skills || [],
        languages: profile.languages || [],
        priceFrom: profile.priceFrom,
        packages: profile.packages || [],
        addOns: profile.addOns || [],
        availability: profile.availability || [],
        faq: profile.faq || [],
        policies: profile.policies || null,
        media: {
          photo: profile.media && profile.media.photo ? profile.media.photo : "",
          gallery: profile.media && profile.media.gallery ? profile.media.gallery : [],
          video: profile.media && profile.media.video ? profile.media.video : [],
          audio: profile.media && profile.media.audio ? profile.media.audio : []
        },
        socials: profile.socials || {},
        contact: profile.contact || {},
        stats: profile.stats || {}
      });
    }) : migrated.profiles;
    migrated.boardPosts = Array.isArray(legacy.boardPosts) ? legacy.boardPosts : migrated.boardPosts;
    migrated.reviews = Array.isArray(legacy.reviews) ? legacy.reviews.map(normalizeReview) : migrated.reviews;
    migrated.chats = Array.isArray(legacy.chats) ? legacy.chats : migrated.chats;
    migrated.deals = Array.isArray(legacy.deals) ? legacy.deals.map(function (deal) {
      return Object.assign({
        leadId: deal.leadId || null,
        quoteId: deal.quoteId || null,
        artistId: deal.artistId || null,
        agreedAmount: numeric(deal.agreedAmount || deal.orderAmount, 0)
      }, deal);
    }) : migrated.deals;
    migrated.leads = Array.isArray(legacy.orders) ? legacy.orders.map(function (order) {
      return {
        id: order.id || newId("lead"),
        userId: order.userId || null,
        profileId: order.profileId || null,
        profileName: order.profileName || "",
        artistId: null,
        customerName: order.customerName || "",
        customerPhone: order.customerPhone || "",
        customerEmail: order.customerEmail || "",
        city: order.city || "",
        venue: order.venue || "",
        eventType: order.eventType || "",
        guestCount: numeric(order.guestCount, 0),
        eventDate: order.eventDate || "",
        eventTime: order.eventTime || "",
        budget: numeric(order.budget, 0),
        language: order.language || "",
        requirements: order.comment || order.requirements || "",
        status: order.status || "new",
        createdAt: order.createdAt || new Date().toISOString()
      };
    }) : migrated.leads;
    migrated.quotes = Array.isArray(legacy.quotes) ? legacy.quotes : [];
    migrated.settings = Object.assign({}, migrated.settings, legacy.settings || {});
    return migrated;
  }

  function ensureDb() {
    const raw = localStorage.getItem(DB_KEY);
    if (raw) {
      try {
        const parsed = JSON.parse(raw);
        parsed.meta = parsed.meta || {};
        parsed.meta.schemaVersion = 6;
        parsed.dictionaries = normalizeDictionaries(parsed.dictionaries);
        parsed.settings = Object.assign({}, createSeed().settings, parsed.settings || {});
        parsed.admins = Array.isArray(parsed.admins) ? parsed.admins.filter(function (admin) {
          return String(admin.email || "").trim().toLowerCase() !== "admin@palan.market";
        }) : [];
        parsed.users = Array.isArray(parsed.users) ? parsed.users.map(normalizeUser) : [];
        parsed.artists = Array.isArray(parsed.artists) ? parsed.artists : [];
        parsed.partners = Array.isArray(parsed.partners) ? parsed.partners : [];
        parsed.profiles = Array.isArray(parsed.profiles) ? parsed.profiles.map(normalizeProfile) : [];
        createSeed().profiles.forEach(function (seedProfile) {
          const seedIndex = parsed.profiles.findIndex(function (profile) { return profile.id === seedProfile.id; });
          if (seedIndex === -1) parsed.profiles.push(normalizeProfile(seedProfile));
          else parsed.profiles[seedIndex] = normalizeProfile(seedProfile);
        });
        parsed.leads = Array.isArray(parsed.leads) ? parsed.leads : [];
        parsed.quotes = Array.isArray(parsed.quotes) ? parsed.quotes : [];
        parsed.deals = Array.isArray(parsed.deals) ? parsed.deals : [];
        parsed.chats = Array.isArray(parsed.chats) ? parsed.chats : [];
        parsed.boardPosts = Array.isArray(parsed.boardPosts) ? parsed.boardPosts : [];
        parsed.reviews = Array.isArray(parsed.reviews) ? parsed.reviews.map(normalizeReview) : [];
        parsed.tickets = Array.isArray(parsed.tickets) ? parsed.tickets : [];
        parsed.documents = Array.isArray(parsed.documents) ? parsed.documents : [];
        parsed.releases = Array.isArray(parsed.releases) ? parsed.releases : [];
        parsed.royaltyReports = Array.isArray(parsed.royaltyReports) ? parsed.royaltyReports : [];
        parsed.payoutRequests = Array.isArray(parsed.payoutRequests) ? parsed.payoutRequests : [];
        parsed.ledgerEntries = Array.isArray(parsed.ledgerEntries) ? parsed.ledgerEntries : [];
        parsed.studioServices = Array.isArray(parsed.studioServices) && parsed.studioServices.length ? parsed.studioServices : createSeed().studioServices;
        parsed.studioBookings = Array.isArray(parsed.studioBookings) ? parsed.studioBookings : [];
        parsed.apiConnections = Array.isArray(parsed.apiConnections) ? parsed.apiConnections : [];
        parsed.notifications = Array.isArray(parsed.notifications) ? parsed.notifications : [];
        parsed.ads = Array.isArray(parsed.ads) ? parsed.ads : [];
        parsed.complaints = Array.isArray(parsed.complaints) ? parsed.complaints : [];
        parsed.adminActions = Array.isArray(parsed.adminActions) ? parsed.adminActions : [];
        localStorage.setItem(DB_KEY, JSON.stringify(parsed));
        return parsed;
      } catch (error) {}
    }
    const migrated = migrateLegacyDb(getLegacyDb());
    localStorage.setItem(DB_KEY, JSON.stringify(migrated));
    return clone(migrated);
  }

  function saveDb(data, fromCloud) {
    if (!fromCloud) recordCloudWriteIntents(data);
    data.meta = data.meta || {};
    data.meta.updatedAt = new Date().toISOString();
    data.meta.schemaVersion = 6;
    data.dictionaries = normalizeDictionaries(data.dictionaries);
    localStorage.setItem(DB_KEY, JSON.stringify(data));
    if (!fromCloud) scheduleCloudSync();
    return data;
  }

  function getDb() {
    return ensureDb();
  }

  function getSession() {
    try {
      return JSON.parse(localStorage.getItem(SESSION_KEY) || "null");
    } catch (error) {
      return null;
    }
  }

  function setSession(session) {
    const next = JSON.stringify(session);
    if (localStorage.getItem(SESSION_KEY) !== next) CLOUD_SESSION_EPOCH++;
    localStorage.setItem(SESSION_KEY, next);
  }

  function clearSession() {
    CLOUD_SESSION_EPOCH++;
    localStorage.removeItem(SESSION_KEY);
  }

  if (typeof window.addEventListener === "function") {
    window.addEventListener("storage", function(event) {
      if (event.key === null || event.key === SESSION_KEY || event.key === authTokenKey()) CLOUD_SESSION_EPOCH++;
    });
  }

  function getCurrentUser() {
    const session = getSession();
    if (!session || session.type !== "user") return null;
    if (!session.authUserId) return null;
    if (window.PalanartAuthBridge && !window.PalanartAuthBridge.isAuthenticated(session.authUserId)) return null;
    return getDb().users.find(function (user) { return user.id === session.id; }) || null;
  }

  function getCurrentArtist() {
    const session = getSession();
    if (!session || session.type !== "artist") return null;
    if (window.PalanartAuthBridge && (!session.authUserId || !window.PalanartAuthBridge.isAuthenticated(session.authUserId))) return null;
    return getDb().artists.find(function (artist) { return artist.id === session.id; }) || null;
  }

  function getCurrentAdmin() {
    const session = getSession();
    if (!session || session.type !== "admin") return null;
    return getDb().admins.find(function (admin) { return admin.id === session.id; }) || null;
  }

  function isOwnerAdminOrigin() {
    if (typeof location === "undefined") return true;
    const host = String(location.hostname || "").toLowerCase();
    return !host || host === "localhost" || host === "127.0.0.1" || host === "::1" || host === "palanart.github.io" || host === "palanart.ru" || host === "www.palanart.ru";
  }

  function getCurrentPartner() {
    const session = getSession();
    if (!session || session.type !== "partner") return null;
    return getDb().partners.find(function (partner) { return partner.id === session.id; }) || null;
  }

  function registerUser(payload) {
    return { ok: false, message: "Регистрация доступна через защищённый сервис на странице user.html." };
  }

  function loginUser(email, password) {
    return { ok: false, message: "Войдите через защищённый сервис на странице user.html. Для старого локального аккаунта нужна регистрация с тем же e-mail." };
  }

  function registerArtistAccount(payload) {
    return { ok: false, message: "Регистрация исполнителя доступна через защищённый сервис на странице artist.html." };
  }

  function loginArtist(email, password) {
    return { ok: false, message: "Войдите через защищённый сервис на странице artist.html. Старые данные сохранены." };
  }

  async function loginAdmin(email, password) {
    if (!isOwnerAdminOrigin()) {
      return { ok: false, message: "Админка доступна только владельцу в закрытой локальной сборке." };
    }
    const admins = (getDb().admins || []).filter(function (item) {
      return String(item.email || "").trim().toLowerCase() !== "admin@palan.market";
    });
    if (!admins.length) return { ok: false, message: "Админ-доступ ещё не создан. Сначала настройте кабинет владельца." };
    const emailValue = (email || "").trim().toLowerCase();
    const admin = admins.find(function (item) {
      return item.email === emailValue;
    });
    if (!admin) return { ok: false, message: "Неверный логин администратора." };
    const passwordOk = await verifyAdminPassword(admin, password);
    if (!passwordOk) return { ok: false, message: "Неверный пароль администратора." };
    // Миграция: после успешного входа пароль хранится только в виде SHA-256 хэша.
    if (!admin.passwordHash) {
      admin.passwordHash = await hashAdminPassword(admin.email, password);
      delete admin.password;
      const db = getDb();
      saveDb(db);
    }
    setSession({ type: "admin", id: admin.id });
    logAdminAction("admin.login", { email: admin.email });
    return { ok: true, admin: admin };
  }

  async function createOwnerAdmin(payload) {
    if (!isOwnerAdminOrigin()) {
      return { ok: false, message: "Создание админ-доступа доступно только в закрытой локальной сборке владельца." };
    }
    const db = getDb();
    db.admins = Array.isArray(db.admins) ? db.admins.filter(function (admin) {
      return String(admin.email || "").trim().toLowerCase() !== "admin@palan.market";
    }) : [];
    if (db.admins.length) return { ok: false, message: "Админ-доступ уже создан." };
    const email = String(payload.email || "").trim().toLowerCase();
    const password = String(payload.password || "");
    const name = String(payload.name || "Владелец Palanart").trim();
    if (!email || !password || password.length < 8) {
      return { ok: false, message: "Укажите e-mail и пароль не короче 8 символов." };
    }
    const admin = {
      id: "admin-owner",
      email: email,
      passwordHash: await hashAdminPassword(email, password),
      name: name,
      createdAt: new Date().toISOString()
    };
    db.admins.push(admin);
    saveDb(db);
    setSession({ type: "admin", id: admin.id });
    logAdminAction("admin.create", { email: email });
    return { ok: true, admin: admin };
  }

  function registerPartnerAccount(payload) {
    const db = getDb();
    const email = (payload.email || "").trim().toLowerCase();
    if (!email || !payload.password || !(payload.companyName || "").trim()) {
      return { ok: false, message: "Заполните название компании, e-mail и пароль." };
    }
    if (db.partners.some(function (partner) { return partner.email === email; })) {
      return { ok: false, message: "Партнёр с таким e-mail уже зарегистрирован." };
    }
    const partner = {
      id: newId("partner"),
      companyName: (payload.companyName || "").trim(),
      labelName: (payload.labelName || payload.companyName || "").trim(),
      email: email,
      phone: (payload.phone || "").trim(),
      password: payload.password,
      contactName: (payload.contactName || "").trim(),
      city: (payload.city || "").trim(),
      website: (payload.website || "").trim(),
      telegram: (payload.telegram || "").trim(),
      artistIds: [],
      team: [],
      createdAt: new Date().toISOString()
    };
    db.partners.unshift(partner);
    saveDb(db);
    setSession({ type: "partner", id: partner.id });
    return { ok: true, partner: partner };
  }

  function loginPartner(email, password) {
    const partner = getDb().partners.find(function (item) {
      return item.email === (email || "").trim().toLowerCase() && item.password === password;
    });
    if (!partner) return { ok: false, message: "Неверный e-mail или пароль партнёра." };
    setSession({ type: "partner", id: partner.id });
    return { ok: true, partner: partner };
  }

  function getArtistsForPartner(partnerId) {
    const db = getDb();
    const partner = db.partners.find(function (item) { return item.id === partnerId; });
    if (!partner) return [];
    partner.artistIds = normalizeArray(partner.artistIds);
    return partner.artistIds.map(function (artistId) {
      return db.artists.find(function (artist) { return artist.id === artistId; }) || null;
    }).filter(Boolean);
  }

  function linkArtistToPartner(partnerId, artistId) {
    const db = getDb();
    const partner = db.partners.find(function (item) { return item.id === partnerId; });
    const artist = db.artists.find(function (item) { return item.id === artistId; });
    if (!partner) return { ok: false, message: "Партнёр не найден." };
    if (!artist) return { ok: false, message: "Артист не найден." };
    partner.artistIds = normalizeArray(partner.artistIds);
    if (partner.artistIds.indexOf(artistId) !== -1) return { ok: false, message: "Артист уже привязан к этому партнёру." };
    partner.artistIds.push(artistId);
    artist.partnerId = partnerId;
    saveDb(db);
    return { ok: true, partner: partner, artist: artist };
  }

  function unlinkArtistFromPartner(partnerId, artistId) {
    const db = getDb();
    const partner = db.partners.find(function (item) { return item.id === partnerId; });
    const artist = db.artists.find(function (item) { return item.id === artistId; });
    if (!partner) return { ok: false, message: "Партнёр не найден." };
    partner.artistIds = normalizeArray(partner.artistIds).filter(function (id) { return id !== artistId; });
    if (artist && artist.partnerId === partnerId) artist.partnerId = null;
    saveDb(db);
    return { ok: true };
  }

  function logout() {
    clearSession();
  }

  function clearExternalSession() {
    const session = getSession();
    if (session && (session.type === "user" || session.type === "artist")) clearSession();
  }

  function ensureExternalUserAccount(payload) {
    if (!payload.authUserId || !window.PalanartAuthBridge || !window.PalanartAuthBridge.isAuthenticated(payload.authUserId)) {
      return { ok: false, message: "Необходим подтверждённый вход." };
    }
    const db = getDb();
    const email = String(payload.email || "").trim().toLowerCase();
    if (!email) return { ok: false, message: "Не удалось определить e-mail аккаунта." };
    let user = db.users.find(function (item) { return item.authUserId === payload.authUserId; }) ||
      db.users.find(function (item) { return item.email === email && !item.authUserId; });
    if (!user) {
      user = normalizeUser({
        id: newId("user"),
        name: payload.name || email,
        email: email,
        phone: payload.phone || "",
        password: "",
        city: payload.city || "",
        createdAt: new Date().toISOString(),
        savedProfiles: [],
        compareProfiles: []
      });
      db.users.unshift(user);
    } else {
      user.name = payload.name || user.name;
      user.phone = payload.phone || user.phone;
      user.city = payload.city || user.city;
    }
    user.authUserId = payload.authUserId;
    user.email = email;
    user.provider = payload.provider || "email";
    user.authProviders = payload.providers || [user.provider];
    user.role = "client";
    user.registeredAt = payload.createdAt || user.createdAt;
    delete user.password;
    saveDb(db);
    setSession({ type: "user", id: user.id, authUserId: payload.authUserId });
    return { ok: true, user: user };
  }

  function ensureExternalArtistAccount(payload) {
    if (!payload.authUserId || !window.PalanartAuthBridge || !window.PalanartAuthBridge.isAuthenticated(payload.authUserId)) {
      return { ok: false, message: "Необходим подтверждённый вход." };
    }
    const db = getDb();
    const email = String(payload.email || "").trim().toLowerCase();
    if (!email) return { ok: false, message: "Не удалось определить e-mail аккаунта." };
    let artist = db.artists.find(function (item) { return item.authUserId === payload.authUserId; }) ||
      db.artists.find(function (item) { return item.email === email && !item.authUserId; });
    if (!artist) {
      artist = {
        id: newId("artist"),
        name: (payload.name || email).trim(),
        email: email,
        phone: (payload.phone || "").trim(),
        telegram: (payload.telegram || "").trim(),
        socials: { instagram: "", youtube: "", vk: "", website: "" },
        photo: (payload.photo || "").trim(),
        password: "",
        profileId: null,
        createdAt: new Date().toISOString()
      };
      db.artists.unshift(artist);
    } else {
      artist.name = payload.name || artist.name;
      artist.phone = payload.phone || artist.phone;
      artist.telegram = payload.telegram || artist.telegram;
      artist.photo = payload.photo || artist.photo;
    }
    artist.authUserId = payload.authUserId;
    artist.email = email;
    artist.provider = payload.provider || "email";
    artist.authProviders = payload.providers || [artist.provider];
    artist.role = "artist";
    artist.registeredAt = payload.createdAt || artist.createdAt;
    delete artist.password;
    saveDb(db);
    setSession({ type: "artist", id: artist.id, authUserId: payload.authUserId });
    return { ok: true, artist: artist };
  }

  function getArtistProfile(artistId) {
    return getDb().profiles.find(function (profile) {
      return profile.artistId === artistId;
    }) || null;
  }

  function getProfileById(profileId) {
    return getDb().profiles.find(function (profile) {
      return profile.id === profileId;
    }) || null;
  }

  function createOrUpdateArtistProfile(artistId, payload) {
    const db = getDb();
    const artist = db.artists.find(function (item) { return item.id === artistId; });
    if (!artist) return { ok: false, message: "Аккаунт исполнителя не найден." };
    let profile = db.profiles.find(function (item) {
      return item.artistId === artistId || item.id === artist.profileId;
    });
    const categories = normalizeArray(payload.categories || payload.role || "host");
    const draft = normalizeProfile({
      id: profile ? profile.id : newId("profile"),
      artistId: artistId,
      ownerName: payload.name || artist.name,
      role: categories[0] || payload.role || "host",
      categories: categories,
      planId: payload.planId || (profile && profile.planId) || "basic",
      featured: getPlan(payload.planId || (profile && profile.planId) || "basic").featured,
      verified: (db.settings.moderationMode || "auto") === "auto" ? true : (profile ? profile.verified : false),
      hidden: false,
      status: (db.settings.moderationMode || "auto") === "auto" ? "approved" : "pending",
      name: payload.name,
      title: payload.title,
      city: payload.city,
      region: payload.region,
      travelRadiusKm: payload.travelRadiusKm,
      tagline: payload.tagline,
      description: payload.description,
      workStyle: payload.workStyle,
      eventFormats: normalizeArray(payload.eventFormats),
      serviceFeatures: normalizeArray(payload.serviceFeatures),
      languages: normalizeArray(payload.languages),
      priceFrom: payload.priceFrom,
      packages: Array.isArray(payload.packages) ? payload.packages : (profile && profile.packages) || [],
      addOns: Array.isArray(payload.addOns) ? payload.addOns : (profile && profile.addOns) || [],
      availability: Array.isArray(payload.availability) ? payload.availability : (profile && profile.availability) || [],
      faq: Array.isArray(payload.faq) && payload.faq.length ? payload.faq : (profile && profile.faq) || DEFAULT_FAQ,
      policies: payload.policies || (profile && profile.policies) || null,
      media: {
        photo: payload.photo || (profile && profile.media && profile.media.photo) || artist.photo || "",
        gallery: Array.isArray(payload.galleryFiles) && payload.galleryFiles.length ? payload.galleryFiles : ((profile && profile.media && profile.media.gallery) || []),
        video: Array.isArray(payload.videoFiles) ? payload.videoFiles : ((profile && profile.media && profile.media.video) || []),
        audio: Array.isArray(payload.audioFiles) ? payload.audioFiles : ((profile && profile.media && profile.media.audio) || [])
      },
      socials: {
        instagram: payload.instagram,
        youtube: payload.youtube,
        vk: payload.vk,
        website: payload.website
      },
      contact: {
        phone: payload.phone || artist.phone,
        email: payload.email || artist.email,
        telegram: payload.telegram || artist.telegram
      },
      stats: (profile && profile.stats) || null
    });

    if (profile) {
      Object.keys(profile).forEach(function (key) {
        delete profile[key];
      });
      Object.assign(profile, draft);
    } else {
      profile = draft;
      db.profiles.unshift(profile);
    }

    artist.name = draft.name;
    artist.phone = draft.contact.phone;
    artist.telegram = draft.contact.telegram;
    artist.socials = clone(draft.socials);
    artist.photo = draft.media.photo;
    artist.profileId = draft.id;
    saveDb(db);
    return { ok: true, profile: profile, artist: artist };
  }

  function updateProfile(id, updates) {
    const db = getDb();
    const profile = db.profiles.find(function (item) { return item.id === id; });
    if (!profile) return null;
    Object.assign(profile, updates || {});
    const normalized = normalizeProfile(profile);
    Object.keys(profile).forEach(function (key) { delete profile[key]; });
    Object.assign(profile, normalized);
    saveDb(db);
    return profile;
  }

  function deleteProfile(id) {
    const db = getDb();
    db.artists.forEach(function (artist) {
      if (artist.profileId === id) artist.profileId = null;
    });
    db.profiles = db.profiles.filter(function (profile) { return profile.id !== id; });
    db.leads = db.leads.filter(function (lead) { return lead.profileId !== id; });
    db.quotes = db.quotes.filter(function (quote) { return quote.profileId !== id; });
    db.deals = db.deals.filter(function (deal) { return deal.profileId !== id; });
    db.chats = db.chats.filter(function (chat) { return chat.profileId !== id; });
    saveDb(db);
  }

  function getProfiles(filters) {
    const options = filters || {};
    const db = getDb();
    return db.profiles.filter(function (profile) {
      if (!options.includeHidden && profile.hidden) return false;
      if (!options.includePending && profile.status !== "approved") return false;
      if (options.category && profile.categories.indexOf(options.category) === -1) return false;
      if (options.city && profile.city.toLowerCase().indexOf(String(options.city).trim().toLowerCase()) === -1) return false;
      if (options.maxPrice && Number(profile.priceFrom || 0) > Number(options.maxPrice || 0)) return false;
      if (options.hasVideo && !(profile.media.video && profile.media.video.length)) return false;
      if (options.language) {
        const languageNeedle = String(options.language).trim().toLowerCase();
        if (!profile.languages.some(function (item) { return item.toLowerCase().indexOf(languageNeedle) !== -1; })) return false;
      }
      if (options.search) {
        const haystack = [
          profile.name,
          profile.title,
          profile.tagline,
          profile.description,
          profile.workStyle
        ].concat(profile.categories.map(categoryLabel), profile.eventFormats, profile.serviceFeatures, profile.languages).join(" ").toLowerCase();
        if (haystack.indexOf(String(options.search).trim().toLowerCase()) === -1) return false;
      }
      return true;
    }).sort(function (left, right) {
      const leftRating = getProfileRating(left.id).average;
      const rightRating = getProfileRating(right.id).average;
      if (options.sortBy === "price_asc") return left.priceFrom - right.priceFrom;
      if (options.sortBy === "price_desc") return right.priceFrom - left.priceFrom;
      if (options.sortBy === "reviews") return getReviewsForProfile(right.id).length - getReviewsForProfile(left.id).length;
      if (options.sortBy === "popular") return (right.stats.profileViews || 0) - (left.stats.profileViews || 0);
      if (options.sortBy === "rating") return rightRating - leftRating;
      return scoreProfile(right, options) - scoreProfile(left, options);
    });
  }

  function scoreProfile(profile, options) {
    let score = 0;
    if (profile.vip) score += 1000;
    if (profile.featured) score += 30;
    if (profile.verified) score += 20;
    score += getProfileRating(profile.id).average * 10;
    score += Math.min(Number(profile.stats.responseRate || 0), 100) / 4;
    score += Math.min(Number(profile.stats.bookingCount || 0), 20);
    if (options && options.category && profile.categories.indexOf(options.category) !== -1) score += 10;
    if (options && options.city && profile.city.toLowerCase().indexOf(String(options.city).trim().toLowerCase()) !== -1) score += 6;
    return score;
  }

  function getProfileRating(profileId) {
    const reviews = getReviewsForProfile(profileId);
    if (!reviews.length) return { average: 0, count: 0 };
    const total = reviews.reduce(function (sum, review) { return sum + Number(review.rating || 0); }, 0);
    return { average: Number((total / reviews.length).toFixed(1)), count: reviews.length };
  }

  function getLeadById(leadId) {
    return getDb().leads.find(function (lead) { return lead.id === leadId; }) || null;
  }

  function createLead(payload) {
    const db = getDb();
    const user = payload.userId ? db.users.find(function (item) { return item.id === payload.userId; }) : null;
    const profile = payload.profileId ? db.profiles.find(function (item) { return item.id === payload.profileId; }) : null;
    const lead = {
      id: newId("lead"),
      userId: payload.userId || null,
      profileId: profile ? profile.id : null,
      profileName: profile ? profile.name : (payload.profileName || "Каталог"),
      artistId: profile ? profile.artistId : null,
      customerName: (payload.customerName || (user && user.name) || "").trim(),
      customerPhone: (payload.customerPhone || (user && user.phone) || "").trim(),
      customerEmail: (payload.customerEmail || (user && user.email) || "").trim(),
      city: (payload.city || "").trim(),
      venue: (payload.venue || "").trim(),
      eventType: (payload.eventType || "").trim(),
      guestCount: numeric(payload.guestCount, 0),
      eventDate: payload.eventDate || "",
      eventTime: payload.eventTime || "",
      budget: numeric(payload.budget, 0),
      language: (payload.language || "").trim(),
      requirements: (payload.requirements || payload.comment || "").trim(),
      status: "new",
      createdAt: new Date().toISOString()
    };
    db.leads.unshift(lead);
    if (profile) {
      profile.stats.leadCount = Number(profile.stats.leadCount || 0) + 1;
      notify("artist", lead.artistId, "Новая заявка: " + (lead.customerName || "клиент") + " · " + (lead.eventDate || "без даты") + (lead.budget ? " · бюджет " + lead.budget.toLocaleString("ru-RU") + " ₽" : ""), { leadId: lead.id }, db);
    } else {
      notify("admin", "all", "Новая заявка без привязки к исполнителю: " + (lead.customerName || "клиент"), { leadId: lead.id }, db);
    }
    saveDb(db);
    return lead;
  }

  var LEAD_STATUS_MESSAGES = {
    in_progress: "Заявка в работе",
    quoted: "Исполнитель прислал предложение",
    accepted: "Предложение принято, переходим к деталям",
    booked: "Сделка подтверждена",
    done: "Сделка завершена",
    cancelled: "Заявка отменена"
  };

  function updateLeadStatus(id, status) {
    const db = getDb();
    const lead = db.leads.find(function (item) { return item.id === id; });
    if (!lead) return null;
    lead.status = status;
    const text = LEAD_STATUS_MESSAGES[status] || ("Статус заявки: " + status);
    if (lead.userId) notify("user", lead.userId, text + " · " + (lead.profileName || ""), { leadId: lead.id }, db);
    if (lead.artistId) notify("artist", lead.artistId, text + " · " + (lead.customerName || "клиент"), { leadId: lead.id }, db);
    saveDb(db);
    return lead;
  }

  function getLeadsForUser(userId) {
    return getDb().leads.filter(function (lead) {
      return lead.userId === userId;
    });
  }

  function getLeadsForArtist(artistId) {
    const profile = getArtistProfile(artistId);
    if (!profile) return [];
    return getDb().leads.filter(function (lead) {
      return lead.profileId === profile.id;
    });
  }

  function ensureDealForLeadInDb(db, lead) {
    let deal = db.deals.find(function (item) { return item.leadId === lead.id; });
    if (deal) return deal;
    deal = {
      id: newId("deal"),
      leadId: lead.id,
      quoteId: null,
      profileId: lead.profileId,
      profileName: lead.profileName,
      artistId: lead.artistId,
      clientUserId: lead.userId || null,
      clientName: lead.customerName,
      clientPhone: lead.customerPhone,
      clientEmail: lead.customerEmail,
      agreedAmount: 0,
      status: lead.status === "booked" ? "booked" : "new",
      createdAt: new Date().toISOString()
    };
    db.deals.unshift(deal);
    db.chats.unshift({
      id: newId("chat"),
      dealId: deal.id,
      leadId: lead.id,
      profileId: lead.profileId,
      profileName: lead.profileName,
      artistId: lead.artistId,
      clientUserId: lead.userId || null,
      clientName: lead.customerName,
      status: "open",
      messages: [
        {
          id: newId("msg"),
          sender: "system",
          text: "Чат открыт по заявке. До подтверждения брони контакты защищены платформой.",
          createdAt: new Date().toISOString()
        }
      ]
    });
    return deal;
  }

  function ensureDealForLead(lead) {
    const db = getDb();
    const deal = ensureDealForLeadInDb(db, lead);
    saveDb(db);
    return deal;
  }

  function createOrOpenChat(payload) {
    const db = getDb();
    if (payload.leadId) {
      const lead = db.leads.find(function (item) { return item.id === payload.leadId; });
      if (lead) return ensureDealForLead(lead);
    }
    const lead = createLead(payload);
    return ensureDealForLead(lead);
  }

  function createQuote(payload) {
    const db = getDb();
    const lead = db.leads.find(function (item) { return item.id === payload.leadId; });
    if (!lead) return { ok: false, message: "Заявка не найдена." };
    const quote = {
      id: newId("quote"),
      leadId: lead.id,
      profileId: lead.profileId,
      artistId: lead.artistId,
      packageName: (payload.packageName || "").trim(),
      amount: numeric(payload.amount, 0),
      depositPercent: numeric(payload.depositPercent, db.settings.defaultDepositPercent),
      includes: (payload.includes || "").trim(),
      comment: (payload.comment || "").trim(),
      status: "sent",
      createdAt: new Date().toISOString()
    };
    db.quotes.unshift(quote);
    const deal = ensureDealForLeadInDb(db, lead);
    deal.quoteId = quote.id;
    deal.agreedAmount = quote.amount;
    deal.status = "quoted";
    lead.status = "quoted";
    const profile = db.profiles.find(function (item) { return item.id === lead.profileId; });
    if (profile) {
      profile.stats.quoteCount = Number(profile.stats.quoteCount || 0) + 1;
    }
    const chat = db.chats.find(function (item) { return item.dealId === deal.id; });
    if (chat) {
      chat.messages.push({
        id: newId("msg"),
        sender: "artist",
        text: "Отправлено предложение: " + (quote.packageName || "персональный пакет") + " на " + Number(quote.amount).toLocaleString("ru-RU") + " ₽.",
        createdAt: new Date().toISOString()
      });
    }
    if (lead.userId) notify("user", lead.userId, "Исполнитель прислал предложение: " + (quote.packageName || "пакет") + " на " + Number(quote.amount).toLocaleString("ru-RU") + " ₽", { leadId: lead.id, quoteId: quote.id }, db);
    saveDb(db);
    return { ok: true, quote: quote, deal: deal };
  }

  function getQuotesForLead(leadId) {
    return getDb().quotes.filter(function (quote) { return quote.leadId === leadId; });
  }

  function getQuotesForUser(userId) {
    const leads = getLeadsForUser(userId).map(function (lead) { return lead.id; });
    return getDb().quotes.filter(function (quote) { return leads.indexOf(quote.leadId) !== -1; });
  }

  function getQuotesForArtist(artistId) {
    return getDb().quotes.filter(function (quote) { return quote.artistId === artistId; });
  }

  function updateQuoteStatus(id, status) {
    const db = getDb();
    const quote = db.quotes.find(function (item) { return item.id === id; });
    if (!quote) return null;
    quote.status = status;
    if (status === "accepted") {
      const lead = db.leads.find(function (item) { return item.id === quote.leadId; });
      const deal = lead
        ? ensureDealForLeadInDb(db, lead)
        : db.deals.find(function (item) { return item.quoteId === quote.id || item.leadId === quote.leadId; });
      if (lead) lead.status = "booked";
      if (deal) {
        deal.quoteId = quote.id;
        deal.agreedAmount = quote.amount;
        deal.status = "booked";
      }
      const profile = db.profiles.find(function (item) { return item.id === quote.profileId; });
      if (profile) {
        profile.stats.bookingCount = Number(profile.stats.bookingCount || 0) + 1;
        const nextCount = Number(profile.stats.bookingCount || 1);
        profile.stats.avgTicket = Math.round(((Number(profile.stats.avgTicket || 0) * Math.max(nextCount - 1, 0)) + Number(quote.amount || 0)) / nextCount);
      }
      notify("artist", quote.artistId, "Предложение принято заказчиком — сделка подтверждена на " + Number(quote.amount).toLocaleString("ru-RU") + " ₽", { leadId: quote.leadId, quoteId: quote.id }, db);
    } else if (status === "rejected") {
      notify("artist", quote.artistId, "Предложение отклонено заказчиком", { leadId: quote.leadId, quoteId: quote.id }, db);
    }
    saveDb(db);
    return quote;
  }

  function getDealsForUser(user) {
    if (!user) return [];
    const userRecord = typeof user === "string"
      ? getDb().users.find(function (item) { return item.id === user || item.email === user; })
      : user;
    if (!userRecord) return [];
    return getDb().deals.filter(function (deal) {
      return deal.clientUserId === userRecord.id || deal.clientEmail === userRecord.email || deal.clientPhone === userRecord.phone;
    });
  }

  function getDealsForArtist(artistId) {
    const profile = getArtistProfile(artistId);
    if (!profile) return [];
    return getDb().deals.filter(function (deal) { return deal.profileId === profile.id; });
  }

  function updateDealStatus(id, status) {
    const db = getDb();
    const deal = db.deals.find(function (item) { return item.id === id; });
    if (!deal) return null;
    deal.status = status;
    const lead = db.leads.find(function (item) { return item.id === deal.leadId; });
    if (lead && (status === "done" || status === "cancelled")) {
      lead.status = status;
    }
    saveDb(db);
    return deal;
  }

  function getChatByDealId(dealId) {
    return getDb().chats.find(function (chat) { return chat.dealId === dealId; }) || null;
  }

  function addChatMessage(dealId, sender, text) {
    const db = getDb();
    const chat = db.chats.find(function (item) { return item.dealId === dealId; });
    if (!chat) return null;
    const cleanText = String(text || "").trim();
    if (!cleanText) return chat;
    chat.messages.push({
      id: newId("msg"),
      sender: sender,
      text: cleanText,
      createdAt: new Date().toISOString()
    });
    saveDb(db);
    return chat;
  }

  function getChatsForArtist(artistId) {
    const profile = getArtistProfile(artistId);
    if (!profile) return [];
    return getDb().chats.filter(function (chat) { return chat.profileId === profile.id; });
  }

  function createBoardPost(payload) {
    const db = getDb();
    const post = {
      id: newId("board"),
      authorType: payload.authorType || "client",
      postType: payload.postType || "request",
      authorId: payload.authorId || null,
      title: (payload.title || "").trim(),
      description: (payload.description || "").trim(),
      category: (payload.category || "").trim(),
      city: (payload.city || "").trim(),
      budget: String(payload.budget == null ? "" : payload.budget).trim(),
      contactName: (payload.contactName || "").trim(),
      contactInfo: (payload.contactInfo || "").trim(),
      replies: Array.isArray(payload.replies) ? payload.replies : [],
      status: (getDb().settings.moderationMode || "auto") === "auto" ? "approved" : "pending",
      expiresAt: payload.expiresAt || null,
      createdAt: new Date().toISOString()
    };
    db.boardPosts.unshift(post);
    saveDb(db);
    // П.7: доска — облако-авторитетная. Синхронный ответ (для UI) + фоновая запись в Supabase.
    // RLS board_insert разрешает автору вставлять только status='pending' (свой),
    // поэтому автосогласование = вставка pending → обновление published (оба шага разрешены автору).
    pushBoardPostToCloud(post);
    return post;
  }

  // П.7: фоновая запись поста доски в Supabase. Гость (без auth) остаётся локальным.
  function pushBoardPostToCloud(post) {
    if (!CLOUD_STATE.enabled) return;
    const uid = currentAuthUid();
    if (!uid) return;
    const row = toRow("boardPosts", post, getDb());
    row.user_id = uid;
    // Шаг 1: вставка как pending (RLS разрешает автору только pending).
    row.status = "pending";
    cloudFetch("palanart_board_posts?select=local_id,id", {
      method: "POST",
      headers: Object.assign(cloudAuthHeaders(), { "Prefer": "return=representation,resolution=ignore-duplicates" }),
      body: JSON.stringify(row)
    }).then(function (res) {
      if (!res.ok) { CLOUD_STATE.lastError = "board_push:" + res.status; return null; }
      const created = (Array.isArray(res.body) && res.body[0]) || {};
      const id = created.id || row.id;
      // Шаг 2: автосогласование — публикуем (автор может обновлять свой пост).
      if (post.status === "approved") {
        return cloudFetch("palanart_board_posts?id=eq." + encodeURIComponent(id), {
          method: "PATCH",
          headers: Object.assign(cloudAuthHeaders(), { "Prefer": "return=minimal" }),
          body: JSON.stringify({ status: "published" })
        }).then(function (r2) { if (!r2.ok) CLOUD_STATE.lastError = "board_publish:" + r2.status; return r2; });
      }
      return res;
    }).catch(function () {});
  }

  function isBoardPostExpired(post) {
    if (!post || !post.expiresAt) return false;
    const ts = new Date(post.expiresAt).getTime();
    if (isNaN(ts)) return false;
    return ts < Date.now();
  }

  function setBoardPostExpiry(postId, expiresAt) {
    const db = getDb();
    const post = db.boardPosts.find(function (item) { return item.id === postId; });
    if (!post) return { ok: false, message: "Объявление не найдено." };
    post.expiresAt = expiresAt || null;
    saveDb(db);
    logAdminAction("board", "Срок публикации «" + post.title + "» → " + (expiresAt ? String(expiresAt).slice(0, 10) : "без срока"));
    return { ok: true, post: post };
  }

  function getBoardPosts(filter) {
    const settings = filter || {};
    return getDb().boardPosts.filter(function (post) {
      if (settings.postType && post.postType !== settings.postType) return false;
      if (settings.status && post.status !== settings.status) return false;
      if (!settings.includePending && post.status === "pending") return false;
      if (!settings.includeHidden && post.status === "hidden") return false;
      if (settings.city && String(post.city || "").toLowerCase() !== String(settings.city).toLowerCase()) return false;
      if (!settings.includeExpired && isBoardPostExpired(post)) return false;
      return true;
    });
  }

  function setBoardPostStatus(postId, status) {
    const db = getDb();
    const post = db.boardPosts.find(function (item) { return item.id === postId; });
    if (!post) return { ok: false, message: "Объявление не найдено." };
    post.status = status;
    saveDb(db);
    logAdminAction("board", "Статус объявления «" + post.title + "» → " + status);
    return { ok: true, post: post };
  }

  function getBoardPostsForOwner(authorType, authorId) {
    return getDb().boardPosts.filter(function (post) {
      return post.authorType === authorType && post.authorId === authorId;
    });
  }

  function replyToBoardPost(postId, payload) {
    const db = getDb();
    const post = db.boardPosts.find(function (item) { return item.id === postId; });
    if (!post) return { ok: false, message: "Объявление не найдено." };
    const reply = {
      id: newId("reply"),
      authorType: payload.authorType || "artist",
      authorId: payload.authorId || null,
      authorName: (payload.authorName || "").trim(),
      contactInfo: (payload.contactInfo || "").trim(),
      message: (payload.message || "").trim(),
      createdAt: new Date().toISOString()
    };
    post.replies.unshift(reply);
    saveDb(db);
    // П.7: отклики — облако-авторитетные. RLS board_update разрешает обновлять только автору,
    // поэтому кросс-пользовательский отклик идёт через RPC add_board_reply (SECURITY DEFINER).
    // Фоновая запись — не блокирует UI. Гость (без auth) остаётся локальным.
    if (CLOUD_STATE.enabled && currentAuthUid()) {
      cloudFetch("rpc/add_board_reply", {
        method: "POST",
        headers: Object.assign(cloudAuthHeaders(), { "Prefer": "return=minimal" }),
        // Ревизия 2: имя автора — reply.authorName (reply.name не существует —
        // было undefined, и в облако уходило 'Гость' даже у именованных авторов).
        body: JSON.stringify({ post_id: postId, name: reply.authorName || "Гость", message: reply.message })
      }).catch(function () {});
    }
    return { ok: true, post: post, reply: reply };
  }

  function createReview(payload) {
    const db = getDb();
    const review = normalizeReview({
      id: newId("review"),
      profileId: payload.profileId,
      authorName: (payload.authorName || "").trim(),
      rating: payload.rating,
      criteria: payload.criteria || null,
      text: (payload.text || "").trim(),
      featured: Boolean(payload.featured),
      createdAt: new Date().toISOString()
    });
    db.reviews.unshift(review);
    saveDb(db);
    return review;
  }

  function getReviewsForProfile(profileId) {
    return getDb().reviews.filter(function (review) { return review.profileId === profileId; });
  }

  function toggleFeaturedReview(reviewId) {
    const db = getDb();
    const review = db.reviews.find(function (item) { return item.id === reviewId; });
    if (!review) return null;
    review.featured = !review.featured;
    saveDb(db);
    return review;
  }

  function toggleFavoriteProfile(userId, profileId) {
    const db = getDb();
    const user = db.users.find(function (item) { return item.id === userId; });
    if (!user) return [];
    user.savedProfiles = normalizeArray(user.savedProfiles);
    const index = user.savedProfiles.indexOf(profileId);
    if (index === -1) user.savedProfiles.push(profileId);
    else user.savedProfiles.splice(index, 1);
    saveDb(db);
    return user.savedProfiles.slice();
  }

  function toggleCompareProfile(userId, profileId) {
    const db = getDb();
    const user = db.users.find(function (item) { return item.id === userId; });
    if (!user) return [];
    user.compareProfiles = normalizeArray(user.compareProfiles);
    const index = user.compareProfiles.indexOf(profileId);
    if (index === -1) {
      if (user.compareProfiles.length >= 3) user.compareProfiles.shift();
      user.compareProfiles.push(profileId);
    } else {
      user.compareProfiles.splice(index, 1);
    }
    saveDb(db);
    return user.compareProfiles.slice();
  }

  function getFavoriteProfiles(userId) {
    const user = getDb().users.find(function (item) { return item.id === userId; });
    if (!user) return [];
    return user.savedProfiles.map(getProfileById).filter(Boolean);
  }

  function getCompareProfiles(userId) {
    const user = getDb().users.find(function (item) { return item.id === userId; });
    if (!user) return [];
    return user.compareProfiles.map(getProfileById).filter(Boolean);
  }

  function createRelease(payload) {
    const db = getDb();
    const release = {
      id: newId("release"),
      artistId: payload.artistId || null,
      partnerId: payload.partnerId || null,
      title: (payload.title || "").trim(),
      type: (payload.type || "single").trim(),
      status: payload.status || "draft",
      genre: (payload.genre || "").trim(),
      releaseDate: payload.releaseDate || "",
      coverUrl: (payload.coverUrl || "").trim(),
      description: (payload.description || "").trim(),
      trackCount: numeric(payload.trackCount, 1),
      language: (payload.language || "").trim(),
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString()
    };
    db.releases.unshift(release);
    saveDb(db);
    return { ok: true, release: release };
  }

  function updateReleaseStatus(releaseId, status) {
    const db = getDb();
    const release = db.releases.find(function (item) { return item.id === releaseId; });
    if (!release) return { ok: false, message: "Релиз не найден." };
    release.status = status;
    release.updatedAt = new Date().toISOString();
    saveDb(db);
    return { ok: true, release: release };
  }

  function getReleasesForArtist(artistId) {
    return getDb().releases.filter(function (release) { return release.artistId === artistId; });
  }

  function getReleasesForPartner(partnerId) {
    return getDb().releases.filter(function (release) { return release.partnerId === partnerId; });
  }

  function createRoyaltyReport(payload) {
    const db = getDb();
    const report = {
      id: newId("report"),
      artistId: payload.artistId || null,
      partnerId: payload.partnerId || null,
      releaseId: payload.releaseId || null,
      periodLabel: (payload.periodLabel || "").trim(),
      grossAmount: numeric(payload.grossAmount, 0),
      netAmount: numeric(payload.netAmount, 0),
      currency: (payload.currency || "RUB").trim(),
      statementUrl: (payload.statementUrl || "").trim(),
      status: payload.status || "published",
      createdAt: new Date().toISOString()
    };
    db.royaltyReports.unshift(report);
    db.documents.unshift({
      id: newId("doc"),
      ownerType: payload.artistId ? "artist" : (payload.partnerId ? "partner" : "shared"),
      ownerId: payload.artistId || payload.partnerId || null,
      kind: "royalty_report",
      title: "Финансовый отчёт · " + ((payload.periodLabel || "").trim() || "Период"),
      status: report.status || "published",
      summary: "Всего " + numeric(payload.grossAmount, 0) + " / к начислению " + numeric(payload.netAmount, 0) + " " + (payload.currency || "RUB"),
      url: (payload.statementUrl || "").trim(),
      createdAt: report.createdAt
    });
    saveDb(db);
    return { ok: true, report: report };
  }

  function getRoyaltyReportsForArtist(artistId) {
    return getDb().royaltyReports.filter(function (report) { return report.artistId === artistId; });
  }

  function getRoyaltyReportsForPartner(partnerId) {
    return getDb().royaltyReports.filter(function (report) { return report.partnerId === partnerId; });
  }

  function createLedgerEntry(payload) {
    const db = getDb();
    const entry = {
      id: newId("ledger"),
      artistId: payload.artistId || null,
      partnerId: payload.partnerId || null,
      type: payload.type || "credit",
      amount: numeric(payload.amount, 0),
      currency: (payload.currency || "RUB").trim(),
      source: (payload.source || "").trim(),
      note: (payload.note || "").trim(),
      createdAt: new Date().toISOString()
    };
    db.ledgerEntries.unshift(entry);
    saveDb(db);
    return { ok: true, entry: entry };
  }

  function getLedgerEntriesForArtist(artistId) {
    return getDb().ledgerEntries.filter(function (entry) { return entry.artistId === artistId; });
  }

  function getLedgerEntriesForPartner(partnerId) {
    return getDb().ledgerEntries.filter(function (entry) { return entry.partnerId === partnerId; });
  }

  function getBalanceForArtist(artistId) {
    return getDb().ledgerEntries.filter(function (entry) { return entry.artistId === artistId; }).reduce(function (sum, entry) {
      return sum + (entry.type === "debit" ? -numeric(entry.amount, 0) : numeric(entry.amount, 0));
    }, 0);
  }

  function getBalanceForPartner(partnerId) {
    return getDb().ledgerEntries.filter(function (entry) { return entry.partnerId === partnerId; }).reduce(function (sum, entry) {
      return sum + (entry.type === "debit" ? -numeric(entry.amount, 0) : numeric(entry.amount, 0));
    }, 0);
  }

  function createPayoutRequest(payload) {
    const db = getDb();
    const request = {
      id: newId("payout"),
      artistId: payload.artistId || null,
      partnerId: payload.partnerId || null,
      amount: numeric(payload.amount, 0),
      currency: (payload.currency || "RUB").trim(),
      status: payload.status || "pending",
      note: (payload.note || "").trim(),
      createdAt: new Date().toISOString()
    };
    db.payoutRequests.unshift(request);
    db.documents.unshift({
      id: newId("doc"),
      ownerType: payload.artistId ? "artist" : (payload.partnerId ? "partner" : "shared"),
      ownerId: payload.artistId || payload.partnerId || null,
      kind: "payout_request",
      title: "Заявка на вывод · " + numeric(payload.amount, 0) + " " + ((payload.currency || "RUB").trim()),
      status: request.status,
      summary: (payload.note || "").trim() || "Заявка на выплату создана в финансовом разделе.",
      url: "",
      createdAt: request.createdAt
    });
    saveDb(db);
    return { ok: true, request: request };
  }

  function createTicket(payload) {
    const db = getDb();
    const ticket = {
      id: newId("ticket"),
      ownerType: payload.ownerType || "artist",
      ownerId: payload.ownerId || null,
      subject: (payload.subject || "").trim(),
      category: (payload.category || "support").trim(),
      priority: (payload.priority || "normal").trim(),
      status: payload.status || "open",
      message: (payload.message || "").trim(),
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString()
    };
    db.tickets.unshift(ticket);
    saveDb(db);
    return { ok: true, ticket: ticket };
  }

  function updateTicketStatus(ticketId, status) {
    const db = getDb();
    const ticket = db.tickets.find(function (item) { return item.id === ticketId; });
    if (!ticket) return { ok: false, message: "Тикет не найден." };
    ticket.status = status || ticket.status;
    ticket.updatedAt = new Date().toISOString();
    saveDb(db);
    return { ok: true, ticket: ticket };
  }

  function getTicketsForOwner(ownerType, ownerId) {
    return getDb().tickets.filter(function (ticket) {
      return ticket.ownerType === ownerType && ticket.ownerId === ownerId;
    });
  }

  function getDocumentsForOwner(ownerType, ownerId) {
    return getDb().documents.filter(function (documentItem) {
      return (documentItem.ownerType === ownerType && documentItem.ownerId === ownerId) || documentItem.ownerType === "shared";
    });
  }

  function getPayoutRequestsForArtist(artistId) {
    return getDb().payoutRequests.filter(function (request) { return request.artistId === artistId; });
  }

  function getPayoutRequestsForPartner(partnerId) {
    return getDb().payoutRequests.filter(function (request) { return request.partnerId === partnerId; });
  }

  function updatePayoutRequestStatus(requestId, status) {
    const db = getDb();
    const request = db.payoutRequests.find(function (item) { return item.id === requestId; });
    if (!request) return { ok: false, message: "Заявка на выплату не найдена." };
    request.status = status || request.status;
    request.updatedAt = new Date().toISOString();
    saveDb(db);
    return { ok: true, request: request };
  }

  function updateStudioBookingStatus(bookingId, status) {
    const db = getDb();
    const booking = db.studioBookings.find(function (item) { return item.id === bookingId; });
    if (!booking) return { ok: false, message: "Бронирование не найдено." };
    booking.status = status || booking.status;
    booking.updatedAt = new Date().toISOString();
    saveDb(db);
    return { ok: true, booking: booking };
  }

  function createStudioBooking(payload) {
    const db = getDb();
    const booking = {
      id: newId("booking"),
      serviceId: payload.serviceId || null,
      customerType: payload.customerType || "artist",
      customerId: payload.customerId || null,
      customerName: (payload.customerName || "").trim(),
      date: payload.date || "",
      time: payload.time || "",
      duration: (payload.duration || "").trim(),
      status: payload.status || "requested",
      note: (payload.note || "").trim(),
      createdAt: new Date().toISOString()
    };
    db.studioBookings.unshift(booking);
    saveDb(db);
    return { ok: true, booking: booking };
  }

  function getStudioServices() {
    return getDb().studioServices || [];
  }

  function getStudioBookingsForCustomer(customerId) {
    return getDb().studioBookings.filter(function (booking) { return booking.customerId === customerId; });
  }

  function getStats() {
    const db = getDb();
    return {
      approvedProfiles: db.profiles.filter(function (profile) { return profile.status === "approved" && !profile.hidden; }).length,
      pendingProfiles: db.profiles.filter(function (profile) { return profile.status === "pending"; }).length,
      users: db.users.length,
      artists: db.artists.length,
      leads: db.leads.length,
      newLeads: db.leads.filter(function (lead) { return lead.status === "new"; }).length,
      quotes: db.quotes.length,
      bookedDeals: db.deals.filter(function (deal) { return deal.status === "booked" || deal.status === "done"; }).length,
      chats: db.chats.length,
      reviews: db.reviews.length,
      featuredProfiles: db.profiles.filter(function (profile) { return profile.featured && profile.status === "approved" && !profile.hidden; }).length,
      partners: db.partners.length,
      releases: db.releases.length,
      royaltyReports: db.royaltyReports.length,
      payoutRequests: db.payoutRequests.length,
      studioBookings: db.studioBookings.length,
      tickets: db.tickets.length,
      documents: db.documents.length
    };
  }

  function getSettings() {
    return getDb().settings;
  }

  function updateSettings(patch) {
    const db = getDb();
    db.settings = Object.assign({}, db.settings || {}, patch || {});
    saveDb(db);
    return db.settings;
  }

  function getDictionaries() {
    const db = getDb();
    return normalizeDictionaries(db.dictionaries);
  }

  function getCities() {
    const db = getDb();
    const seen = {};
    const result = [];
    function addCity(city) {
      const value = String(city || "").trim();
      const key = value.toLowerCase();
      if (!value || seen[key]) return;
      seen[key] = true;
      result.push(value);
    }
    const hiddenSet = {};
    (Array.isArray(db.dictionaries && db.dictionaries.hiddenCities) ? db.dictionaries.hiddenCities : []).forEach(function (city) {
      hiddenSet[String(city || "").trim().toLowerCase()] = true;
    });
    (getDictionaries().cities || CITY_OPTIONS).forEach(addCity);
    (db.profiles || []).forEach(function (profile) { if (!hiddenSet[String(profile.city || "").toLowerCase()]) addCity(profile.city); });
    (db.leads || []).forEach(function (lead) { if (!hiddenSet[String(lead.city || "").toLowerCase()]) addCity(lead.city); });
    (db.boardPosts || []).forEach(function (post) { if (!hiddenSet[String(post.city || "").toLowerCase()]) addCity(post.city); });
    return result.filter(function (city) { return !hiddenSet[city.toLowerCase()]; });
  }

  function getOrdersForArtist(artistId) {
    return getLeadsForArtist(artistId);
  }

  function updateOrderStatus(id, status) {
    return updateLeadStatus(id, status);
  }

  function respondToOrder(orderId, artistId, message) {
    const db = getDb();
    const lead = db.leads.find(function (item) { return item.id === orderId; });
    if (!lead) return { ok: false, message: "Заявка не найдена." };
    if (lead.artistId && lead.artistId !== artistId) return { ok: false, message: "Эта заявка не относится к вашему профилю." };
    const deal = ensureDealForLead(lead);
    lead.status = "replied";
    deal.status = "replied";
    addChatMessage(deal.id, "artist", message || "Здравствуйте! Посмотрел заявку и готов обсудить детали.");
    updateLeadStatus(orderId, "replied");
    updateDealStatus(deal.id, "replied");
    return { ok: true, order: lead, deal: deal };
  }

  function resetDb() {
    const current = getDb();
    const ownerAdmins = (current.admins || []).filter(function (admin) {
      return String(admin.email || "").trim().toLowerCase() !== "admin@palan.market";
    });
    const fresh = createSeed();
    fresh.admins = ownerAdmins;
    localStorage.setItem(DB_KEY, JSON.stringify(fresh));
    clearSession();
    return clone(fresh);
  }

  // ==================== УВЕДОМЛЕНИЯ (внутри платформы) ====================

  function notify(targetType, targetId, message, meta, db) {
    const data = db || getDb();
    if (!Array.isArray(data.notifications)) data.notifications = [];
    const item = {
      id: newId("ntf"),
      targetType: targetType || "user",
      targetId: targetId || null,
      message: String(message || "").slice(0, 500),
      meta: meta || {},
      read: false,
      createdAt: new Date().toISOString()
    };
    data.notifications.unshift(item);
    if (data.notifications.length > 500) data.notifications = data.notifications.slice(0, 500);
    saveDb(data);
    queueEmailForNotification(targetType, targetId, item.message, data);
    queueTelegramForNotification(targetType, targetId, item.message, data);
    return item;
  }

  function queueTelegramForNotification(targetType, targetId, message, data) {
    if (typeof window === "undefined" || !window.PalanartTelegram) return;
    var label = targetType === "user" ? "Заказчик" : "Исполнитель";
    var contact = null;
    if (targetType === "user") {
      var user = (data.users || []).find(function (u) { return u.id === targetId; });
      contact = user ? (user.name || user.email) : null;
    } else if (targetType === "artist") {
      var artist = (data.artists || []).find(function (a) { return a.id === targetId; });
      contact = artist ? (artist.name || artist.email) : null;
    }
    var prefix = contact ? ("[" + label + ": " + contact + "] ") : ("[" + label + "] ");
    window.PalanartTelegram.queueTelegram(prefix + message, { targetType: targetType, targetId: targetId });
  }

  function queueEmailForNotification(targetType, targetId, message, data) {
    if (typeof window === "undefined" || !window.PalanartEmail) return;
    var email = null;
    if (targetType === "user") {
      var user = (data.users || []).find(function (u) { return u.id === targetId; });
      email = user ? user.email : null;
    } else if (targetType === "artist") {
      var artist = (data.artists || []).find(function (a) { return a.id === targetId; });
      email = artist ? artist.email : null;
    }
    if (!email) return;
    window.PalanartEmail.queueEmail(email, "Palanart: " + message, message);
  }

  function getNotificationsForOwner(ownerType, ownerId) {
    const db = getDb();
    return (db.notifications || []).filter(function (item) {
      return item.targetType === ownerType && item.targetId === ownerId;
    });
  }

  function getUnreadNotificationCount(ownerType, ownerId) {
    return getNotificationsForOwner(ownerType, ownerId).filter(function (item) { return !item.read; }).length;
  }

  function markNotificationsRead(ownerType, ownerId) {
    const db = getDb();
    let changed = false;
    (db.notifications || []).forEach(function (item) {
      if (item.targetType === ownerType && item.targetId === ownerId && !item.read) {
        item.read = true;
        changed = true;
      }
    });
    if (changed) saveDb(db);
    return changed;
  }

  // ==================== РЕКЛАМА И БАННЕРЫ ====================
  // Слоты: hero (главная), catalog (каталог), profile (карточка исполнителя), board (доска объявлений).
  // Пустые слоты не рендерятся — место просто не занимает.

  var AD_SLOTS = [
    { id: "hero", label: "Главная страница (баннер)" },
    { id: "catalog", label: "Каталог исполнителей" },
    { id: "profile", label: "Карточка исполнителя" },
    { id: "board", label: "Доска объявлений" }
  ];

  function createAd(payload) {
    const db = getDb();
    if (!Array.isArray(db.ads)) db.ads = [];
    const title = String(payload.title || "").trim();
    if (!title) return { ok: false, message: "Укажите название объявления." };
    const now = new Date();
    const ad = {
      id: newId("ad"),
      title: title,
      text: String(payload.text || "").trim().slice(0, 1000),
      slot: AD_SLOTS.some(function (slot) { return slot.id === payload.slot; }) ? payload.slot : "hero",
      city: String(payload.city || "").trim(),
      imageUrl: String(payload.imageUrl || "").trim(),
      linkUrl: String(payload.linkUrl || "").trim(),
      startDate: payload.startDate || now.toISOString().slice(0, 10),
      endDate: payload.endDate || "",
      status: payload.status || "active",
      views: 0,
      clicks: 0,
      createdAt: now.toISOString(),
      createdBy: payload.createdBy || "admin"
    };
    db.ads.unshift(ad);
    saveDb(db);
    logAdminAction("ad.create", { adId: ad.id, title: ad.title, slot: ad.slot });
    return { ok: true, ad: ad };
  }

  function updateAd(id, patch) {
    const db = getDb();
    const ad = (db.ads || []).find(function (item) { return item.id === id; });
    if (!ad) return { ok: false, message: "Объявление не найдено." };
    ["title", "text", "slot", "city", "imageUrl", "linkUrl", "startDate", "endDate", "status"].forEach(function (key) {
      if (patch[key] !== undefined) ad[key] = String(patch[key]).trim();
    });
    saveDb(db);
    logAdminAction("ad.update", { adId: id });
    return { ok: true, ad: ad };
  }

  function deleteAd(id) {
    const db = getDb();
    const before = (db.ads || []).length;
    db.ads = (db.ads || []).filter(function (item) { return item.id !== id; });
    if (db.ads.length !== before) {
      saveDb(db);
      logAdminAction("ad.delete", { adId: id });
    }
    return { ok: true };
  }

  function getAds(filter) {
    const db = getDb();
    let list = (db.ads || []).slice();
    if (filter && filter.slot) list = list.filter(function (item) { return item.slot === filter.slot; });
    if (filter && filter.status) list = list.filter(function (item) { return item.status === filter.status; });
    return list;
  }

  function getActiveAds(slot) {
    const today = new Date().toISOString().slice(0, 10);
    return (getDb().ads || []).filter(function (item) {
      if (item.slot !== slot || item.status !== "active") return false;
      if (item.startDate && item.startDate > today) return false;
      if (item.endDate && item.endDate < today) return false;
      return true;
    });
  }

  function trackAdEvent(adId, kind) {
    const db = getDb();
    const ad = (db.ads || []).find(function (item) { return item.id === adId; });
    if (!ad) return;
    if (kind === "click") ad.clicks = Number(ad.clicks || 0) + 1;
    else ad.views = Number(ad.views || 0) + 1;
    saveDb(db);
    // П.7: счётчики рекламы — облако-авторитетные. Инкремент идёт через RPC track_ad_event
    // (SECURITY DEFINER, обход RLS), чтобы просмотры/переходы сохранялись в Supabase,
    // а не только в localStorage. Фоновая запись — не блокирует рендер витрины.
    adminTrackAdEvent(adId, kind).catch(function () {});
  }

  // ==================== ЖАЛОБЫ И ТЕХНИЧЕСКИЕ ОБРАЩЕНИЯ ====================

  // П.7: обращения — облако-авторитетная коллекция. Запись идёт напрямую в Supabase
  // (та же логика, что у adminCreateComplaint). Возвращает Promise.
  function createComplaint(payload) {
    // П.7: обращения — облако-авторитетные. Синхронный локальный ответ (для UI) +
    // фоновая запись в Supabase. Гость (без auth) тоже создаёт — RLS complaints_insert
    // разрешает authenticated и anon.
    const db = getDb();
    if (!Array.isArray(db.complaints)) db.complaints = [];
    const subject = String(payload.subject || "").trim();
    const text = String(payload.text || "").trim();
    if (!subject || !text) return { ok: false, message: "Заполните тему и описание обращения." };
    const item = {
      id: newId("cmp"),
      type: payload.type || "error",
      subject: subject.slice(0, 200),
      text: text.slice(0, 3000),
      contact: String(payload.contact || "").trim().slice(0, 200),
      page: String(payload.page || "").slice(0, 300),
      status: "new",
      reply: "",
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString()
    };
    db.complaints.unshift(item);
    saveDb(db);
    notify("admin", "all", "Новое обращение: " + item.subject, { complaintId: item.id });
    pushComplaintToCloud(item);
    return { ok: true, complaint: item };
  }

  // П.7: фоновая запись обращения в Supabase (дurable). Не блокирует UI.
  function pushComplaintToCloud(item) {
    if (!CLOUD_STATE.enabled) return;
    const row = toRow("complaints", item, getDb());
    cloudFetch("palanart_complaints?select=local_id,id", {
      method: "POST",
      headers: Object.assign(cloudAuthHeaders(), { "Prefer": "return=representation,resolution=ignore-duplicates" }),
      body: JSON.stringify(row)
    }).then(function (res) {
      if (!res.ok) CLOUD_STATE.lastError = "complaint_push:" + res.status;
    }).catch(function () {});
  }

  function getComplaints(status) {
    const list = (getDb().complaints || []).slice();
    return status ? list.filter(function (item) { return item.status === status; }) : list;
  }

  function updateComplaintStatus(id, status, reply) {
    const db = getDb();
    const item = (db.complaints || []).find(function (entry) { return entry.id === id; });
    if (!item) return { ok: false, message: "Обращение не найдено." };
    item.status = status;
    if (reply !== undefined) item.reply = String(reply).trim();
    item.updatedAt = new Date().toISOString();
    saveDb(db);
    logAdminAction("complaint.update", { complaintId: id, status: status });
    return { ok: true, complaint: item };
  }

  // ==================== ЖУРНАЛ АДМИНИСТРАТИВНЫХ ДЕЙСТВИЙ ====================

  function logAdminAction(action, details) {
    const db = getDb();
    if (!Array.isArray(db.adminActions)) db.adminActions = [];
    const admin = getCurrentAdmin();
    db.adminActions.unshift({
      id: newId("adm"),
      action: String(action || "").slice(0, 100),
      details: details || {},
      adminEmail: admin ? admin.email : "system",
      createdAt: new Date().toISOString()
    });
    if (db.adminActions.length > 1000) db.adminActions = db.adminActions.slice(0, 1000);
    saveDb(db);
  }

  function getAdminActions() {
    return (getDb().adminActions || []).slice();
  }

  // ==================== БЛОКИРОВКА АККАУНТОВ ====================

  function setAccountBlocked(accountType, accountId, blocked) {
    const db = getDb();
    const key = accountType === "artist" ? "artists" : (accountType === "partner" ? "partners" : "users");
    const account = (db[key] || []).find(function (item) { return item.id === accountId; });
    if (!account) return { ok: false, message: "Аккаунт не найден." };
    account.blocked = Boolean(blocked);
    account.blockedAt = blocked ? new Date().toISOString() : null;
    saveDb(db);
    logAdminAction(blocked ? "user.block" : "user.unblock", { type: accountType, id: accountId });
    return { ok: true, account: account };
  }

  // ==================== УПРАВЛЕНИЕ СЛОВАРЯМИ (ГОРОДА, КАТЕГОРИИ) ====================

  function addCity(city) {
    const name = String(city || "").trim();
    if (!name) return { ok: false, message: "Укажите название города." };
    const db = getDb();
    const cities = db.dictionaries.cities || [];
    if (cities.some(function (item) { return item.toLowerCase() === name.toLowerCase(); })) {
      return { ok: false, message: "Город уже есть в списке." };
    }
    cities.push(name);
    saveDb(db);
    logAdminAction("city.add", { city: name });
    return { ok: true, cities: getCities() };
  }

  function removeCity(city) {
    const name = String(city || "").trim();
    const key = name.toLowerCase();
    const db = getDb();
    const before = (db.dictionaries.cities || []).length;
    db.dictionaries.cities = (db.dictionaries.cities || []).filter(function (item) { return String(item).toLowerCase() !== key; });
    // Город из списка по умолчанию скрываем через hiddenCities,
    // чтобы mergeCityOptions не возвращал его обратно.
    if (!Array.isArray(db.dictionaries.hiddenCities)) db.dictionaries.hiddenCities = [];
    if (CITY_OPTIONS.indexOf(name) !== -1 && !db.dictionaries.hiddenCities.some(function (item) { return String(item).toLowerCase() === key; })) {
      db.dictionaries.hiddenCities.push(name);
    }
    db.dictionaries.hiddenCities = db.dictionaries.hiddenCities.filter(function (item) { return String(item).trim() !== ""; });
    if ((db.dictionaries.cities || []).length !== before || CITY_OPTIONS.indexOf(name) !== -1) {
      saveDb(db);
      logAdminAction("city.remove", { city: name });
    }
    return { ok: true, cities: getCities() };
  }

  function addCategory(categoryId, label, group) {
    const id = String(categoryId || "").trim().toLowerCase().replace(/[^a-z0-9_-]/g, "-");
    const name = String(label || "").trim();
    if (!id || !name) return { ok: false, message: "Укажите идентификатор и название категории." };
    const db = getDb();
    const list = db.dictionaries.categories || [];
    if (list.some(function (item) { return item.id === id; })) return { ok: false, message: "Категория с таким id уже существует." };
    list.push({ id: id, label: name, group: String(group || "Сервис") });
    saveDb(db);
    logAdminAction("category.add", { id: id, label: name });
    return { ok: true };
  }

  function updateCategory(categoryId, patch) {
    const db = getDb();
    const list = db.dictionaries.categories || [];
    const item = list.find(function (entry) { return entry.id === categoryId; });
    if (!item) return { ok: false, message: "Категория не найдена." };
    if (patch.label) item.label = String(patch.label).trim();
    if (patch.group) item.group = String(patch.group).trim();
    saveDb(db);
    logAdminAction("category.update", { id: categoryId });
    return { ok: true };
  }

  function removeCategory(categoryId) {
    const db = getDb();
    const before = (db.dictionaries.categories || []).length;
    db.dictionaries.categories = (db.dictionaries.categories || []).filter(function (item) { return item.id !== categoryId; });
    if ((db.dictionaries.categories || []).length !== before) {
      saveDb(db);
      logAdminAction("category.remove", { id: categoryId });
    }
    return { ok: true };
  }

  // ==================== ХЭШИРОВАНИЕ ПАРОЛЕЙ АДМИНА (SHA-256) ====================

  function sha256Hex(input) {
    const enc = new TextEncoder().encode(String(input));
    return crypto.subtle.digest("SHA-256", enc).then(function (buffer) {
      return Array.prototype.map.call(new Uint8Array(buffer), function (byte) {
        return byte.toString(16).padStart(2, "0");
      }).join("");
    });
  }

  async function hashAdminPassword(email, password) {
    const salt = String(email || "").trim().toLowerCase() + "::palanart";
    return sha256Hex(salt + "::" + String(password || ""));
  }

  async function verifyAdminPassword(admin, password) {
    if (admin.passwordHash) {
      const candidate = await hashAdminPassword(admin.email, password);
      return candidate === admin.passwordHash;
    }
    // Миграция: старые записи с паролем в открытом виде.
    return admin.password === password;
  }

  // ==================== SYNC С SUPABASE (облако — основная БД) ====================
  // Облако (Supabase, таблицы palanart_*) — источник правды. localStorage —
  // вспомогательный кеш текущей сессии: мгновенный отклик офлайн + буфер до
  // синхронизации. Данные привязаны к реальным идентификаторам Supabase Auth
  // (user_id = auth.users.id). Права проверяет RLS на сервере (schema.sql).
  // Маппинг local_id (строковый id приложения) -> uuid облака хранится в
  // localStorage, чтобы связывать FK (profile_id, lead_id, customer_user_id).

  var CLOUD_STATE = { ready: null, enabled: false, lastError: "", missingTables: {}, pendingChecked: false, currentUserId: null };
  var CLOUD_SYNC_DEBOUNCE = null;
  var CLOUD_IDMAP_KEY = "palanart_cloud_id_map_v1";
  // Порядок push важен: сначала родители (profiles), потом дети (leads/quotes/...).
  var CLOUD_PUSH_ORDER = ["profiles", "leads", "quotes", "deals", "reviews", "boardPosts", "ads", "complaints", "notifications"];

  // П.6: разделы, подключаемые к Supabase миграцией 2.4.
  // Активируются ТОЛЬКО после применения миграции 2.4 (проба в initCloudSync).
  // До этого они не участвуют в синхронизации — работающее поведение не меняется.
  var CLOUD_TABLES_PENDING = {
    chats: "palanart_chats",
    releases: "palanart_releases",
    royaltyReports: "palanart_royalty_reports",
    ledgerEntries: "palanart_ledger_entries",
    payoutRequests: "palanart_payout_requests",
    studioBookings: "palanart_studio_bookings",
    documents: "palanart_documents",
    tickets: "palanart_tickets"
  };
  var CLOUD_PUSH_ORDER_PENDING = ["chats", "releases", "royaltyReports", "ledgerEntries", "payoutRequests", "studioBookings", "documents", "tickets"];

  // П.6 ревизия: кэш результата пробы таблиц миграции 2.4.
  // «missing» живёт 30 минут: после применения 2.4 разделы подключатся
  // автоматически без обновления кода. «ok» — бессрочно (таблицы не исчезают).
  var PENDING_PROBE_KEY = "palanart_pending_probe_v1";
  var PENDING_PROBE_TTL_MS = 30 * 60 * 1000;

  function readPendingProbeCache() {
    try {
      var raw = localStorage.getItem(PENDING_PROBE_KEY);
      if (!raw) return null;
      var parsed = JSON.parse(raw);
      if (!parsed || !parsed.status || !parsed.ts) return null;
      if (parsed.status === "missing" && (Date.now() - parsed.ts) > PENDING_PROBE_TTL_MS) return null;
      return parsed;
    } catch (error) { return null; }
  }

  function writePendingProbeCache(status) {
    try { localStorage.setItem(PENDING_PROBE_KEY, JSON.stringify({ status: status, ts: Date.now() })); } catch (error) { /* ignore */ }
  }

  function enablePendingTables() {
    CLOUD_STATE.pendingEnabled = true;
    for (var pk in CLOUD_TABLES_PENDING) {
      if (Object.prototype.hasOwnProperty.call(CLOUD_TABLES_PENDING, pk)) CLOUD_TABLES[pk] = CLOUD_TABLES_PENDING[pk];
    }
  }

  // Есть ли повод проверять таблицы 2.4: локальные данные в pending-разделах
  // или уже известный облачный id-mapping для них. Без повода — не шлём
  // запрос, который до применения 2.4 вернёт 404 в консоль на каждой загрузке.
  function hasLocalPendingData() {
    var db = getDb();
    for (var i = 0; i < CLOUD_PUSH_ORDER_PENDING.length; i++) {
      var key = CLOUD_PUSH_ORDER_PENDING[i];
      var arr = db[key];
      if (Array.isArray(arr) && arr.length) return true;
    }
    var map = loadIdMap();
    for (var j = 0; j < CLOUD_PUSH_ORDER_PENDING.length; j++) {
      var k2 = CLOUD_PUSH_ORDER_PENDING[j];
      if (map[k2] && Object.keys(map[k2]).length) return true;
    }
    return false;
  }

  // Ленивая проба таблиц миграции 2.4 (один раз за сессию + кэш в localStorage).
  async function ensurePendingTables() {
    if (CLOUD_STATE.pendingChecked) return CLOUD_STATE.pendingEnabled;
    CLOUD_STATE.pendingChecked = true;
    var cached = readPendingProbeCache();
    if (cached && cached.status === "ok") {
      enablePendingTables();
      return true;
    }
    if (cached && cached.status === "missing") return false;
    var probe24 = await cloudFetch("palanart_chats?select=id&limit=1").catch(function () { return { ok: false, status: 0 }; });
    if (probe24.ok) {
      writePendingProbeCache("ok");
      enablePendingTables();
      return true;
    }
    writePendingProbeCache("missing");
    return false;
  }

  var CLOUD_TABLES = {
    profiles: "palanart_profiles",
    leads: "palanart_leads",
    quotes: "palanart_quotes",
    deals: "palanart_deals",
    reviews: "palanart_reviews",
    boardPosts: "palanart_board_posts",
    ads: "palanart_ads",
    complaints: "palanart_complaints",
    notifications: "palanart_notifications"
  };

  function cloudConfig() {
    try {
      const cfg = window.PalanartAuthConfig || {};
      return { url: cfg.supabaseUrl, key: cfg.supabaseAnonKey };
    } catch (error) {
      return { url: "", key: "" };
    }
  }

  // Ключ localStorage, в котором Supabase SDK хранит сессию:
  // "sb-<project_ref>-auth-token" (project_ref — из URL проекта).
  function authTokenKey() {
    const cfg = cloudConfig();
    const match = String(cfg.url || "").match(/https?:\/\/([a-z0-9]+)\./i);
    return "sb-" + (match ? match[1] : "oimwiyncaxffcijqtmzf") + "-auth-token";
  }

  // Сессия из хранилища SDK. Поддерживаются ОБА формата:
  // - новый (supabase-js v2.1xx): плоский объект { access_token, refresh_token, expires_at, user };
  // - старый: { session: { access_token, ... } }.
  // Без этой поддержки cloudAuthHeaders() не передавал Authorization,
  // и админ-REST работал анонимно (обнаружено браузерным тестом 04.12).
  function readStoredSession() {
    try {
      const raw = localStorage.getItem(authTokenKey());
      if (!raw) return null;
      const parsed = JSON.parse(raw);
      if (!parsed || typeof parsed !== "object") return null;
      const session = (parsed.session && typeof parsed.session === "object") ? parsed.session : parsed;
      if (!session.access_token) return null;
      return session;
    } catch (error) { return null; }
  }

  function cloudAuthHeaders() {
    const cfg = cloudConfig();
    const headers = { "apikey": cfg.key, "Content-Type": "application/json" };
    // merge 2026-12-04: обе ветки независимо исправили поддержку обоих форматов сессии;
    // оставляем вариант с динамическим authTokenKey() и общим readStoredSession().
    const session = readStoredSession();
    if (session) headers.Authorization = "Bearer " + session.access_token;
    return headers;
  }

  // Текущая сессия Supabase (п. 3): сервер проверяет JWT,
  // клиент читает payload только для отображения.
  function adminGetSession() {
    const session = readStoredSession();
    if (!session) return null;
    let payload = {};
    try {
      const b64 = String(session.access_token).split(".")[1] || "";
      payload = JSON.parse(atob(b64.replace(/-/g, "+").replace(/_/g, "/")));
    } catch (decodeError) { payload = {}; }
    return {
      userId: payload.sub || null,
      email: payload.email || null,
      expiresAt: session.expires_at ? new Date(session.expires_at * 1000) : null
    };
  }

  // Выход: удаляем сессию из хранилища SDK (п. 20 ТЗ).
  async function adminSignOut() {
    try { localStorage.removeItem(authTokenKey()); } catch (error) { /* ignore */ }
    return { ok: true };
  }

  async function cloudFetch(path, init) {
    const cfg = cloudConfig();
    if (!cfg.url || !cfg.key) return { ok: false, status: 0, body: null };
    try {
      const response = await fetch(cfg.url + "/rest/v1/" + path, Object.assign({
        method: "GET",
        headers: cloudAuthHeaders()
      }, init || {}));
      let body = null;
      try { body = await response.json(); } catch (parseError) { body = null; }
      return { ok: response.ok, status: response.status, body: body };
    } catch (networkError) {
      return { ok: false, status: 0, body: null };
    }
  }

  // ---- Маппинг local_id -> uuid облака (для FK) ----
  function loadIdMap() {
    try {
      const raw = localStorage.getItem(CLOUD_IDMAP_KEY);
      const parsed = raw ? JSON.parse(raw) : {};
      return (parsed && typeof parsed === "object") ? parsed : {};
    } catch (error) { return {}; }
  }
  function saveIdMap(map) {
    try { localStorage.setItem(CLOUD_IDMAP_KEY, JSON.stringify(map)); } catch (error) { /* quota */ }
  }
  function cloudUuidFor(collection, localId) {
    if (!localId) return null;
    const map = loadIdMap();
    return (map[collection] && map[collection][localId]) || null;
  }
  function rememberCloudId(collection, localId, uuid) {
    if (!localId || !uuid) return;
    const map = loadIdMap();
    if (!map[collection]) map[collection] = {};
    map[collection][localId] = uuid;
    saveIdMap(map);
  }

  // ---- Привязка к Supabase Auth (user_id = auth.users.id) ----
  function currentAuthUid() {
    try {
      const session = getSession();
      return (session && session.authUserId) ? session.authUserId : null;
    } catch (error) { return null; }
  }
  function authUidForLocalUser(localUserId, db) {
    if (!localUserId) return null;
    const user = (db.users || []).find(function (u) { return u.id === localUserId; });
    return user ? (user.authUserId || null) : null;
  }
  function authUidForLocalArtist(localArtistId, db) {
    if (!localArtistId) return null;
    const artist = (db.artists || []).find(function (a) { return a.id === localArtistId; });
    return artist ? (artist.authUserId || null) : null;
  }
  // Владелец карточки: сам профиль несёт authUserId либо ссылается на
  // исполнителя (artistId), у которого хранится authUserId (п. 4).
  function profileAuthUid(profile, db) {
    if (profile && profile.authUserId) return profile.authUserId;
    if (profile && profile.artistId) return authUidForLocalArtist(profile.artistId, db);
    return null;
  }

  // ---- Мапперы локальный объект <-> строка облака ----
  // Типизированные колонки нужны для RLS/индексов; весь объект дублируется в
  // data jsonb, чтобы pull не терял поля без типизированной колонки.
  // Бюджет объявления доски хранится в `budget` (строка, напр. "от 50000");
  // извлекаем первое число для плоской колонки price (фильтры/сортировка).
  function budgetToNumber(price, budget) {
    if (price != null && price !== "") {
      const n = Number(price);
      if (!isNaN(n)) return n;
    }
    if (budget != null && budget !== "") {
      const m = String(budget).replace(/\s/g, "").match(/\d+(?:[.,]\d+)?/);
      if (m) {
        const n = Number(m[0].replace(",", "."));
        if (!isNaN(n)) return n;
      }
    }
    return null;
  }

  function toRow(collection, item, db) {
    const row = { local_id: item.id, data: cloudWriteData(item) };
    const ts = item.updatedAt || item.createdAt || new Date().toISOString();
    row.updated_at = ts;
    row.created_at = item.createdAt || ts;
    if (collection === "profiles") {
      // Схема 2.1: PK (id) = FK (id) REFERENCES auth.users(id).
      // id строки = auth uid владельца карточки; role = роль аккаунта
      // (client/artist/admin), а не категория (категория — в row.category).
      const ownerUid = profileAuthUid(item, db);
      row.id = ownerUid;
      row.user_id = ownerUid;
      row.name = item.name || "";
      row.full_name = item.name || "";
      row.role = "artist";
      row.slug = item.slug || "";
      row.category = Array.isArray(item.categories) ? item.categories.join(",") : (item.category || "");
      row.city = item.city || "";
      row.price_min = item.priceFrom != null ? Number(item.priceFrom) : (item.priceMin != null ? Number(item.priceMin) : null);
      row.price_max = item.priceMax != null ? Number(item.priceMax) : null;
      row.description = item.description || "";
      row.phone = (item.contact && item.contact.phone) || item.phone || "";
      row.email = (item.contact && item.contact.email) || item.email || "";
      row.photo_url = (item.media && item.media.photo) || item.photo || "";
      row.portfolio = Array.isArray(item.portfolio) ? item.portfolio : (item.media && item.media.gallery) || [];
      row.videos = Array.isArray(item.videos) ? item.videos : (item.media && item.media.video) || [];
      row.skills = Array.isArray(item.skills) ? item.skills : (Array.isArray(item.serviceFeatures) ? item.serviceFeatures : []);
      row.languages = Array.isArray(item.languages) ? item.languages : [];
      // П.8: БД check (status in ('pending','published','hidden','blocked'));
      // локально одобренный профиль имеет status 'approved'. Без маппинга
      // push в облако падал бы с ошибкой 23514 (not_null_violation/check).
      row.status = item.status === "approved" ? "published" : (item.status || "pending");
      row.is_vip = !!(item.vip || item.isVip);
      row.vip_until = item.vipUntil || null;
      row.featured = !!item.featured;
      row.rating = item.rating != null ? Number(item.rating) : 0;
      row.reviews_count = item.reviewsCount != null ? Number(item.reviewsCount) : 0;
    } else if (collection === "leads") {
      row.customer_user_id = authUidForLocalUser(item.userId, db);
      row.profile_id = cloudUuidFor("profiles", item.profileId);
      row.event_date = item.eventDate || null;
      row.city = item.city || "";
      row.budget_min = item.budgetMin != null ? Number(item.budgetMin) : null;
      row.budget_max = item.budgetMax != null ? Number(item.budgetMax) : null;
      row.event_type = item.eventType || "";
      row.description = item.description || "";
      row.contact_name = item.contactName || "";
      row.contact_phone = item.contactPhone || "";
      row.contact_email = item.contactEmail || "";
      row.status = item.status || "new";
    } else if (collection === "quotes") {
      row.lead_id = cloudUuidFor("leads", item.leadId);
      row.profile_id = cloudUuidFor("profiles", item.profileId);
      row.amount = item.amount != null ? Number(item.amount) : null;
      row.currency = item.currency || "RUB";
      row.message = item.message || "";
      row.status = item.status || "sent";
    } else if (collection === "deals") {
      row.lead_id = cloudUuidFor("leads", item.leadId);
      row.quote_id = cloudUuidFor("quotes", item.quoteId);
      row.profile_id = cloudUuidFor("profiles", item.profileId);
      row.customer_user_id = authUidForLocalUser(item.userId || item.clientUserId, db);
      row.amount = item.agreedAmount != null ? Number(item.agreedAmount) : (item.amount != null ? Number(item.amount) : null);
      row.currency = item.currency || "RUB";
      // Schema 2.3 has no local_id on deals; data.id keeps the local identity.
      delete row.local_id;
      const dealStatus = item.status || "active";
      row.status = dealStatus === "done" ? "completed" :
        (["active","completed","cancelled","disputed"].includes(dealStatus) ? dealStatus : "active");
    } else if (collection === "reviews") {
      row.profile_id = cloudUuidFor("profiles", item.profileId);
      row.customer_user_id = authUidForLocalUser(item.userId, db);
      row.deal_id = cloudUuidFor("deals", item.dealId);
      row.author_name = item.authorName || "";
      row.rating = item.rating != null ? Number(item.rating) : 0;
      row.text = item.text || "";
      row.featured = !!item.featured;
      row.status = item.status || "published";
    } else if (collection === "boardPosts") {
      row.user_id = item.authUserId || authUidForLocalUser(item.userId || item.authorId, db) || authUidForLocalArtist(item.authorId, db);
      row.title = item.title || "";
      row.post_type = item.postType || "";
      row.city = item.city || "";
      row.description = item.description || "";
      row.contact_info = item.contactInfo || "";
      // createBoardPost хранит бюджет в `budget` (строка); поддерживаем и `price` (число).
      row.price = budgetToNumber(item.price, item.budget);
      // БД: status check (status in ('pending','published','hidden','expired')); локально approved=published.
      row.status = item.status === "approved" ? "published" : (item.status || "pending");
      row.expires_at = item.expiresAt || null;
      row.replies = Array.isArray(item.replies) ? item.replies : [];
    } else if (collection === "ads") {
      row.slot = item.slot || "";
      row.title = item.title || "";
      row.image_url = item.imageUrl || "";
      row.link_url = item.linkUrl || "";
      // createAd хранит текст в `text`; поддерживаем и `description`.
      row.description = item.description || item.text || "";
      row.status = item.status || "active";
      // createAd хранит даты в startDate/endDate (YYYY-MM-DD); поддерживаем и startsAt/endsAt.
      row.starts_at = item.startsAt || item.startDate || null;
      row.ends_at = item.endsAt || item.endDate || null;
      row.views = item.views != null ? Number(item.views) : 0;
      row.clicks = item.clicks != null ? Number(item.clicks) : 0;
    } else if (collection === "complaints") {
      row.user_id = item.authUserId || authUidForLocalUser(item.userId, db);
      row.type = item.type || "error";
      row.subject = item.subject || "";
      row.text = item.text || "";
      row.contact = item.contact || "";
      row.page = item.page || "";
      row.status = item.status || "new";
    } else if (collection === "notifications") {
      row.user_id = item.authUserId || (item.targetType === "artist" ? authUidForLocalArtist(item.targetId, db) : authUidForLocalUser(item.targetId, db));
      // БД: role check (role in ('customer','artist')) — локальный 'user' мапим в 'customer'
      row.role = item.targetType === "artist" ? "artist" : "customer";
      row.message = item.message || "";
      row.meta = item.meta || {};
      row.read = !!item.read;
    }
    if (collection === "reviews" || collection === "notifications") delete row.updated_at;
    return row;
  }

  function fromRow(collection, row) {
    // П.7: плоские колонки — авторитетный источник (дизайн миграции 2.3).
    // data jsonb — это снапшот на момент создания; частичные PATCH (смена статуса,
    // VIP, счётчики, срок публикации) обновляют ТОЛЬКО плоские колонки, поэтому data
    // может устареть. Наносим плоские колонки поверх data, чтобы читать свежие значения.
    // rowToPlainObject возвращает только непустые плоские значения, поэтому пустые
    // колонки не затирают содержимое data.
    let item;
    if (row.data && typeof row.data === "object" && Object.keys(row.data).length) {
      item = Object.assign({}, row.data, rowToPlainObject(row));
    } else {
      item = rowToPlainObject(row);
    }
    Object.keys(item).forEach(function (key) { if (key.indexOf('_cloud') === 0) delete item[key]; });
    item.id = cloudLocalId(collection, row);
    if (collection === "deals") {
      const phase = row.data && row.data.status;
      if (row.status === "active" && ["new","quoted","booked","replied","active"].includes(phase)) item.status = phase;
      if (row.status === "completed") item.status = "done";
      if (row.amount != null) item.agreedAmount = Number(row.amount);
    }
    // БД хранит статус доски 'published'; локально это 'approved'.
    if (collection === "boardPosts" && item.status === "published") item.status = "approved";
    // П.8: профили — то же самое. БД: check (status in ('pending','published',
    // 'hidden','blocked')); локально каталог фильтрует status === "approved".
    // Без этого маппинга одобренные облачные анкеты не показывались бы в каталоге.
    if (collection === "profiles" && (item.status === "published" || (!row.status && !row.updated_at))) item.status = "approved";
    // Профили: в БД role = роль аккаунта (client/artist/admin),
    // локально role = категория. Восстанавливаем категорию из category.
    if (collection === "profiles") {
      if (Array.isArray(item.categories) && item.categories.length) {
        item.role = item.categories[0];
      } else if (row.role && row.role !== "artist") {
        item.role = row.role;
      }
    }
    return item;
  }

  function rowToPlainObject(row) {
    const item = {};
    const map = [
      ["name","name"],["slug","slug"],["city","city"],["description","description"],
      ["phone","phone"],["email","email"],["status","status"],["message","message"],
      ["text","text"],["title","title"],["subject","subject"],["contact","contact"],
      ["page","page"],["currency","currency"],["authorName","author_name"],
      ["eventType","event_type"],["postType","post_type"],["contactInfo","contact_info"],
      ["contactName","contact_name"],["contactPhone","contact_phone"],["contactEmail","contact_email"],
      ["expiresAt","expires_at"],["slot","slot"],["budget","budget"],
      ["imageUrl","image_url"],["linkUrl","link_url"],
      ["startsAt","starts_at"],["endsAt","ends_at"]
    ];
    map.forEach(function (pair) { if (row[pair[1]] != null) item[pair[0]] = row[pair[1]]; });
    // Публичное представление хранит фото в photo_url; локально это photo.
    if (row.photo_url != null && item.photo == null) item.photo = row.photo_url;
    // Боевая таблица хранит имя в full_name; локально это name.
    if (row.full_name != null) { item.fullName = row.full_name; if (item.name == null) item.name = row.full_name; }
    if (row.role != null) item.role = row.role;
    const num = [
      ["priceMin","price_min"],["priceMax","price_max"],["budgetMin","budget_min"],
      ["budgetMax","budget_max"],["amount","amount"],["rating","rating"],
      ["reviewsCount","reviews_count"],["price","price"],["views","views"],["clicks","clicks"]
    ];
    num.forEach(function (pair) { if (row[pair[1]] != null) item[pair[0]] = Number(row[pair[1]]); });
    const bool = [["isVip","is_vip"],["featured","featured"],["read","read"]];
    bool.forEach(function (pair) { if (row[pair[1]] != null) item[pair[0]] = !!row[pair[1]]; });
    // Локальные алиасы: vip (из is_vip), priceFrom (из price_min).
    if (item.vip == null && item.isVip != null) item.vip = item.isVip;
    if (item.priceFrom == null && item.priceMin != null) item.priceFrom = item.priceMin;
    if (row.category) item.categories = String(row.category).split(",").filter(Boolean);
    // Реклама: плоская колонка description хранит текст объявления; локально это `text`.
    if (item.text == null && row.description != null) item.text = row.description;
    // Даты рекламы: плоские starts_at/ends_at -> локальные startDate/endDate (YYYY-MM-DD).
    if (item.startDate == null && row.starts_at) item.startDate = String(row.starts_at).slice(0, 10);
    if (item.endDate == null && row.ends_at) item.endDate = String(row.ends_at).slice(0, 10);
    if (row.skills) item.skills = row.skills;
    if (row.languages) item.languages = row.languages;
    if (row.portfolio) item.portfolio = row.portfolio;
    if (row.videos) item.videos = row.videos;
    if (row.replies) item.replies = row.replies;
    if (row.meta) item.meta = row.meta;
    if (row.created_at) item.createdAt = row.created_at;
    if (row.updated_at) item.updatedAt = row.updated_at;
    return item;
  }

  // Automatic writes require the verified application account and SDK session
  // to agree. The server still enforces the real JWT and RLS.
  function cloudWriteIdentity() {
    const uid = currentAuthUid();
    const sdk = readStoredSession();
    const bridge = window.PalanartAuthBridge;
    if (!uid || !sdk || !sdk.user || sdk.user.id !== uid ||
        !bridge || !bridge.isAuthenticated(uid)) return null;
    return { uid: uid, token: sdk.access_token, epoch: CLOUD_SESSION_EPOCH };
  }

  function sameCloudWriteIdentity(identity) {
    const now = cloudWriteIdentity();
    return !!(now && identity && now.uid === identity.uid && now.token === identity.token && now.epoch === identity.epoch);
  }

  // This is an INSERT/UPSERT gate, not a general UPDATE permission check.
  // UPDATE-only participants must use PATCH (next step); never grant INSERT
  // just because the participant can UPDATE an existing row.
  function canAutoPushRow(collection, item, row, db, uid, admin) {
    if (!item || !item.id || !row || !uid) return false;
    if (item._cloudSyncedBy && item._cloudSyncedBy !== uid) return false;
    switch (collection) {
      case "profiles": return row.id === uid && row.user_id === uid;
      case "leads": return row.customer_user_id === uid &&
        (!item.profileId || !!row.profile_id);
      case "quotes": return row.profile_id === uid && !!row.lead_id;
      case "deals": return row.profile_id === uid && !!row.lead_id && !!row.customer_user_id;
      case "reviews": return row.customer_user_id === uid && !!row.profile_id;
      case "boardPosts": return row.user_id === uid;
      case "notifications": return row.user_id === uid;
      case "ads": return admin;
      case "complaints": return admin && row.user_id === uid;
      // Pending migration 2.4 needs its own permissions before auto-push.
      default: return false;
    }
  }

  // Only explicit local edits may enter the automatic write queue.
  // Cache metadata is never part of a cloud payload.
  function cloudWriteData(item) {
    const data = {};
    Object.keys(item || {}).forEach(function (key) {
      if (key.indexOf("_cloud") !== 0) data[key] = item[key];
    });
    return data;
  }

  function cloudDiffKeys(before, after) {
    return Array.from(new Set(Object.keys(before || {}).concat(Object.keys(after || {}))))
      .filter(function (key) {
        return JSON.stringify((before || {})[key]) !== JSON.stringify((after || {})[key]);
      });
  }

  function cloudPatchColumns(collection, before, after, beforeDb, afterDb) {
    const a = before ? toRow(collection, before, beforeDb) : {};
    const b = toRow(collection, after, afterDb);
    const immutable = ["id", "local_id", "data", "created_at", "updated_at", "user_id",
      "customer_user_id", "profile_id", "lead_id", "deal_id"];
    return cloudDiffKeys(a, b).filter(function (key) {
      return immutable.indexOf(key) === -1;
    });
  }

  function recordCloudWriteIntents(data) {
    let previous;
    try { previous = JSON.parse(localStorage.getItem(DB_KEY) || "null"); }
    catch (error) { return; }
    if (!previous) return;
    const identity = cloudWriteIdentity();
    // These collections have explicit creation APIs. Do not replay their
    // INSERTs from the automatic cache synchronization.
    const directCreate = { ads: true, complaints: true, boardPosts: true };
    const collections = ["profiles", "leads", "quotes", "deals", "reviews",
      "notifications", "ads", "complaints", "boardPosts"];
    collections.forEach(function (collection) {
      const old = new Map((previous[collection] || []).filter(Boolean).map(function (item) { return [item.id, item]; }));
      (data[collection] || []).forEach(function (item) {
        if (!item || !item.id) return;
        const before = old.get(item.id);
        const pending = before && before._cloudPending;
        const base = before && before._cloudVersion;
        if (base) item._cloudVersion = base;
        if (pending) item._cloudPending = pending;
        if (before && before._cloudUnconfirmed) item._cloudUnconfirmed = true;
        const keys = cloudDiffKeys(cloudWriteData(before), cloudWriteData(item));
        if (!keys.length) return;
        item._cloudUnconfirmed = true;
        if (!identity || (pending && pending.uid !== identity.uid)) {
          if (pending) item._cloudPending = Object.assign({}, pending, { blocked: true });
          return;
        }
        if (pending && pending.blocked) return;
        const columns = cloudPatchColumns(collection, before, item, previous, data);
        if (pending) {
          item._cloudPending = Object.assign({}, pending, {
            rev: newId("write"), keys: Array.from(new Set(pending.keys.concat(keys))),
            columns: Array.from(new Set(pending.columns.concat(columns)))
          });
          return;
        }
        let mode;
        if (!before) {
          if (directCreate[collection] || item._cloudSyncedAt ||
              item._cloudVersion || cloudUuidFor(collection, item.id)) return;
          const row = toRow(collection, item, data);
          const ownCustomer = authUidForLocalUser(item.userId, data) === identity.uid;
          const profile = (data.profiles || []).find(function (p) { return p.id === item.profileId; });
          const ownTargetProfile = profileAuthUid(profile, data) === identity.uid;
          const permitted = canAutoPushRow(collection, item, row, data, identity.uid, false) ||
            ((collection === "leads" || collection === "reviews") && ownCustomer) ||
            ((collection === "quotes" || collection === "deals") && ownTargetProfile);
          if (!permitted || (item._cloudSyncedBy && item._cloudSyncedBy !== identity.uid)) return;
          mode = collection === "profiles" ? "profile-init" : "insert";
        } else {
          // A legacy or unobserved row cannot be safely classified as new.
          // Preserve it locally, without silently creating or overwriting it.
          if (!base || base.uid !== identity.uid || !base.id || !base.version) return;
          mode = "update";
        }
        item._cloudPending = {
          uid: identity.uid, mode: mode, rev: newId("write"),
          keys: keys, columns: columns, attempted: false
        };
      });
    });
  }

  function cloudLocalId(collection, row) {
    if (!row) return null;
    if (collection === "deals") return (row.data && typeof row.data.id === "string" && row.data.id) || row.id;
    return row.local_id || null;
  }

  // Actual schema 2.3: reviews and notifications have no updated_at.
  // Compare their complete server snapshot, including JSON and flat values.
  function cloudStableJson(value) {
    if (Array.isArray(value)) return "[" + value.map(cloudStableJson).join(",") + "]";
    if (value && typeof value === "object") return "{" + Object.keys(value).sort().map(function(key) {
      return JSON.stringify(key) + ":" + cloudStableJson(value[key]);
    }).join(",") + "}";
    return JSON.stringify(value);
  }

  function cloudVersion(collection, row) {
    if (!row || !row.id) return null;
    if (collection === "reviews" || collection === "notifications") {
      // Only a full row from the API is a usable snapshot.
      if (!row.created_at || !row.data || !row.local_id) return null;
      return "snapshot:" + cloudStableJson(row);
    }
    return row.updated_at || null;
  }

  function cloudVersionFilter(collection, remote) {
    if (collection !== "reviews" && collection !== "notifications") {
      return "&updated_at=eq." + encodeURIComponent(remote.updated_at);
    }
    // Atomic equality conditions guard against changes after the read.
    return Object.keys(remote).filter(function(key) { return key !== "id"; }).map(function(key) {
      const value = remote[key];
      return "&" + encodeURIComponent(key) + "=" + (value === null ? "is.null" :
        "eq." + encodeURIComponent(typeof value === "object" ? JSON.stringify(value) : String(value)));
    }).join("");
  }

  function cloudWriteSelect(collection) {
    if (collection === "deals") return "id,data,updated_at";
    if (collection === "profiles") return "id,local_id,updated_at,status,is_vip,vip_until,featured,rating,reviews_count";
    if (collection === "reviews" || collection === "notifications") return "*";
    return "id,local_id,updated_at";
  }

  function cloudWriteHeaders(identity) {
    return Object.assign(cloudAuthHeaders(), {
      Authorization: "Bearer " + identity.token, Prefer: "return=representation"
    });
  }

  async function canPatchCloudRow(collection, row, identity) {
    const uid = identity.uid;
    switch (collection) {
      case "profiles": return row.user_id === uid;
      case "leads": return row.customer_user_id === uid || row.profile_id === uid;
      case "quotes": {
        if (row.profile_id === uid) return true;
        if (!row.lead_id || !sameCloudWriteIdentity(identity)) return false;
        const lead = await cloudFetch("palanart_leads?id=eq." + encodeURIComponent(row.lead_id) + "&select=customer_user_id", {
          method: "GET", headers: cloudWriteHeaders(identity)
        });
        return sameCloudWriteIdentity(identity) && lead.ok && Array.isArray(lead.body) &&
          lead.body.length === 1 && lead.body[0].customer_user_id === uid;
      }
      case "deals": return row.customer_user_id === uid || row.profile_id === uid;
      case "reviews": return row.customer_user_id === uid;
      case "notifications":
      case "boardPosts": return row.user_id === uid;
      case "ads":
      case "complaints": {
        const res = await cloudFetch("rpc/is_admin", {
          method: "POST", headers: cloudWriteHeaders(identity), body: "{}"
        });
        return sameCloudWriteIdentity(identity) && res.ok && res.body === true;
      }
      default: return false;
    }
  }

  // Existing records use optimistic PATCH. Zero rows is a conflict or an
  // inaccessible/deleted record, never a reason to INSERT again.
  var CLOUD_WRITES_IN_FLIGHT = new Set();

  async function syncCollectionToCloud(collectionKey, expectedIdentity) {
    if (!expectedIdentity) {
      const identity = cloudWriteIdentity();
      if (!identity) return;
      return enqueueCloudSync(function() { return syncCollectionToCloud(collectionKey, identity); });
    }
    if (!CLOUD_STATE.enabled || !sameCloudWriteIdentity(expectedIdentity)) return;
    const table = CLOUD_TABLES[collectionKey];
    const identity = cloudWriteIdentity();
    if (!table || !identity) return;
    const ids = (getDb()[collectionKey] || []).filter(function (item) {
      return item && item._cloudPending && item._cloudPending.uid === identity.uid && !item._cloudPending.blocked;
    }).map(function (item) { return item.id; });
    for (const id of ids) {
      if (!sameCloudWriteIdentity(identity)) return;
      const lock = collectionKey + ":" + id;
      if (CLOUD_WRITES_IN_FLIGHT.has(lock)) continue;
      CLOUD_WRITES_IN_FLIGHT.add(lock);
      try {
        const db = getDb();
        const item = (db[collectionKey] || []).find(function (entry) { return entry.id === id; });
        const intent = item && item._cloudPending;
        if (!intent || intent.uid !== identity.uid || intent.blocked) continue;
        const row = toRow(collectionKey, item, db);
        let method, query, payload, expectedId = null;
        if (intent.mode === "update") {
          const base = item._cloudVersion;
          if (!base || base.uid !== identity.uid || !base.id || !base.version) continue;
          const byId = table + "?id=eq." + encodeURIComponent(base.id);
          const read = await cloudFetch(byId + "&select=*", { method: "GET", headers: cloudWriteHeaders(identity) });
          if (!sameCloudWriteIdentity(identity)) return;
          const remote = read.ok && Array.isArray(read.body) && read.body.length === 1 ? read.body[0] : null;
          if (!remote || remote.id !== base.id || cloudLocalId(collectionKey, remote) !== id || cloudVersion(collectionKey, remote) !== base.version) {
            CLOUD_STATE.lastError = "write-conflict:" + collectionKey + ":" + id;
            continue;
          }
          if (!await canPatchCloudRow(collectionKey, remote, identity)) continue;
          if (!sameCloudWriteIdentity(identity)) return;
          const latest = (getDb()[collectionKey] || []).find(function (entry) { return entry.id === id; });
          if (!latest || !latest._cloudPending || latest._cloudPending.rev !== intent.rev || latest._cloudPending.blocked) continue;
          payload = {};
          intent.columns.forEach(function (key) {
            if (Object.prototype.hasOwnProperty.call(row, key)) payload[key] = row[key];
          });
          const immutable = ["id", "userId", "authUserId", "artistId", "profileId",
            "leadId", "clientUserId", "targetId", "targetType", "authorId"];
          const changes = intent.keys.filter(function (key) { return immutable.indexOf(key) === -1; });
          if (changes.length) {
            payload.data = cloudWriteData(remote.data);
            changes.forEach(function (key) {
              if (Object.prototype.hasOwnProperty.call(row.data, key)) payload.data[key] = row.data[key];
              else delete payload.data[key];
            });
          }
          if (collectionKey !== "reviews" && collectionKey !== "notifications") payload.updated_at = new Date(Math.max(Date.now(), (Date.parse(base.version) || 0) + 1)).toISOString();
          method = "PATCH";
          expectedId = base.id;
          if (collectionKey === "notifications") {
            // Read acknowledgement is monotonic. Do not copy private messages
            // or notification JSON into REST filter URLs or rewrite the body.
            if (intent.keys.some(function(key) { return key !== "read"; }) || item.read !== true || remote.read !== false) {
              CLOUD_STATE.lastError = "notification-update-conflict:" + id;
              continue;
            }
            payload = { read: true };
            query = byId + "&read=eq.false&user_id=eq." + encodeURIComponent(identity.uid) + "&select=*";
          } else {
            query = byId + cloudVersionFilter(collectionKey, remote) + "&select=" + cloudWriteSelect(collectionKey);
          }
        } else {
          if (!canAutoPushRow(collectionKey, item, row, db, identity.uid, false)) continue;
          payload = Object.assign({}, row);
          if (intent.mode === "profile-init" && collectionKey === "profiles") {
            // Auth creates the row. Attach a first card only to an unused row.
            method = "PATCH";
            expectedId = identity.uid;
            query = table + "?id=eq." + encodeURIComponent(identity.uid) + "&local_id=is.null&select=" + cloudWriteSelect(collectionKey);
            delete payload.id;
            delete payload.user_id;
            delete payload.created_at;
          } else if (intent.mode === "insert" && !intent.attempted) {
            if (cloudUuidFor(collectionKey, id)) continue;
            method = "POST";
            query = table + "?select=" + cloudWriteSelect(collectionKey);
            // Record the attempt before sending. An ambiguous response must
            // not cause a second INSERT (possibly after a server deletion).
            item._cloudPending = Object.assign({}, intent, { attempted: true });
            localStorage.setItem(DB_KEY, JSON.stringify(db));
          } else continue;
        }
        if (!sameCloudWriteIdentity(identity)) return;
        const result = await cloudFetch(query, {
          method: method, headers: cloudWriteHeaders(identity), body: JSON.stringify(payload)
        });
        if (!sameCloudWriteIdentity(identity)) return;
        if (result.status === 404 || (result.body && result.body.code === "PGRST205")) {
          CLOUD_STATE.missingTables[table] = true;
          CLOUD_STATE.lastError = "table-missing:" + table;
          return;
        }
        const ack = result.ok && Array.isArray(result.body) && result.body.length === 1 ? result.body[0] : null;
        const version = cloudVersion(collectionKey, ack);
        if (!ack || !ack.id || cloudLocalId(collectionKey, ack) !== id || !version || (expectedId && ack.id !== expectedId)) {
          CLOUD_STATE.lastError = "write-unconfirmed:" + collectionKey + ":" + id;
          // Retry only after explicit rejection, never after timeout or conflict.
          if (method === "POST" && [400, 401, 403, 422].indexOf(result.status) !== -1) {
            const freshDb = getDb();
            const fresh = (freshDb[collectionKey] || []).find(function (entry) { return entry.id === id; });
            if (fresh && fresh._cloudPending && fresh._cloudPending.uid === identity.uid) {
              fresh._cloudPending.attempted = false;
              localStorage.setItem(DB_KEY, JSON.stringify(freshDb));
            }
          }
          continue;
        }
        rememberCloudId(collectionKey, id, ack.id);
        const freshDb = getDb();
        const fresh = (freshDb[collectionKey] || []).find(function (entry) { return entry.id === id; });
        if (!fresh || !fresh._cloudPending || fresh._cloudPending.uid !== identity.uid || fresh._cloudPending.blocked) continue;
        fresh._cloudVersion = { uid: identity.uid, id: ack.id, version: version };
        fresh._cloudSyncedBy = identity.uid;
        fresh._cloudSyncedAt = new Date().toISOString();
        if (fresh._cloudPending.rev === intent.rev) {
          delete fresh._cloudPending;
          delete fresh._cloudUnconfirmed;
          if (ack.updated_at) fresh.updatedAt = ack.updated_at;
          // A database trigger can reject self-publication or VIP changes.
          // Reflect the confirmed columns, not the locally requested status.
          if (collectionKey === "profiles") {
            if (ack.status) fresh.status = ack.status === "published" ? "approved" : ack.status;
            if (typeof ack.is_vip === "boolean") { fresh.vip = ack.is_vip; fresh.isVip = ack.is_vip; }
            if (typeof ack.featured === "boolean") fresh.featured = ack.featured;
            if (ack.vip_until !== undefined) fresh.vipUntil = ack.vip_until;
            if (ack.rating != null) fresh.rating = Number(ack.rating);
            if (ack.reviews_count != null) fresh.reviewsCount = Number(ack.reviews_count);
          }
        } else {
          // Keep the newer edit, now based on the confirmed server version.
          fresh._cloudPending = Object.assign({}, fresh._cloudPending, {
            mode: "update", attempted: false,
            keys: cloudDiffKeys(row.data, cloudWriteData(fresh)),
            columns: cloudPatchColumns(collectionKey, item, fresh, db, freshDb)
          });
        }
        localStorage.setItem(DB_KEY, JSON.stringify(freshDb));
      } finally {
        CLOUD_WRITES_IN_FLIGHT.delete(lock);
      }
    }
  }

  // One queue for all background/explicit writes and initial pulls.
  // Web Locks also serialize participating tabs on the same origin when available.
  var CLOUD_SYNC_TAIL = Promise.resolve();
  function enqueueCloudSync(job) {
    const run = CLOUD_SYNC_TAIL.then(function() {
      if (typeof navigator !== "undefined" && navigator.locks && typeof navigator.locks.request === "function") {
        return navigator.locks.request("palanart-cloud-sync", { mode: "exclusive" }, job);
      }
      return job();
    });
    CLOUD_SYNC_TAIL = run.catch(function() { CLOUD_STATE.lastError = "sync-job-failed"; });
    return run;
  }

  function syncAllToCloud() {
    const identity = cloudWriteIdentity();
    if (!identity) return Promise.resolve();
    return enqueueCloudSync(function() { return runCloudPush(identity); });
  }

  async function runCloudPush(identity) {
    if (!CLOUD_STATE.enabled || !sameCloudWriteIdentity(identity)) return;
    // П.6 ревизия: появились локальные данные в pending-разделах, а проба ещё
    // не делалась — пробуем сейчас (момент появления данных), чтобы сразу
    // запушить в облако, если таблицы уже созданы.
    if (!CLOUD_STATE.pendingEnabled && !CLOUD_STATE.pendingChecked && hasLocalPendingData()) {
      await ensurePendingTables();
    }
    if (!sameCloudWriteIdentity(identity)) return;
    // П.6: динамический порядок — базовые коллекции + pending (если миграция 2.4 применена).
    var order = CLOUD_PUSH_ORDER.slice();
    if (CLOUD_STATE.pendingEnabled) {
      for (var i = 0; i < CLOUD_PUSH_ORDER_PENDING.length; i++) order.push(CLOUD_PUSH_ORDER_PENDING[i]);
    }
    for (var j = 0; j < order.length; j++) {
      if (!sameCloudWriteIdentity(identity)) break;
      await syncCollectionToCloud(order[j], identity).catch(function () { CLOUD_STATE.lastError = "sync-error:" + order[j]; });
      if (!CLOUD_STATE.enabled || !sameCloudWriteIdentity(identity)) break;
    }
  }

  // П.3: синхронная запись ОДНОЙ записи в облако с проверкой результата.
  // Возвращает { ok: true } (включая «облако выключено» — локальная модель)
  // или { ok: false, status, error } — UI обязан показать ошибку, а не успех.
  async function cloudUpsertItem(collectionKey, item) {
    const identity = cloudWriteIdentity();
    if (!CLOUD_STATE.enabled || !CLOUD_TABLES[collectionKey] || !identity || !item || !item.id) {
      return { ok: false, error: "Облачная запись недоступна. Данные сохранены локально." };
    }
    await syncAllToCloud();
    if (!sameCloudWriteIdentity(identity)) return { ok: false, error: "Сессия изменилась." };
    const saved = (getDb()[collectionKey] || []).find(function(entry) { return entry.id === item.id; });
    if (saved && !saved._cloudPending && !saved._cloudUnconfirmed && saved._cloudVersion && saved._cloudVersion.uid === identity.uid && saved._cloudSyncedBy === identity.uid) {
      return { ok: true, status: saved.status };
    }
    return { ok: false, error: "Сервер не подтвердил сохранение. Локальные данные сохранены." };
  }

  function scheduleCloudSync() {
    if (CLOUD_SYNC_DEBOUNCE) clearTimeout(CLOUD_SYNC_DEBOUNCE);
    CLOUD_SYNC_DEBOUNCE = null;
    const identity = cloudWriteIdentity();
    if (CLOUD_STATE.ready === false || !identity) return;
    CLOUD_SYNC_DEBOUNCE = setTimeout(function () {
      CLOUD_SYNC_DEBOUNCE = null;
      if (sameCloudWriteIdentity(identity)) syncAllToCloud().catch(function () {});
    }, 1500);
  }

  // ---- Pull (облако -> кеш) ----
  // Схема 2.1: каталог (profiles) тянем из публичного представления —
  // только опубликованные карточки, без phone/email. Прямая таблица
  // доступна владельцу/админу (свои данные), анониму — только view.
  var CLOUD_PULL_TABLES = { profiles: "palanart_profiles_public" };
  var CLOUD_PUBLIC_PULL = { profiles: true, ads: true, boardPosts: true, reviews: true };

  function cloudReadContext() {
    const sdk = readStoredSession();
    const identity = cloudWriteIdentity();
    return { uid: currentAuthUid(), token: sdk ? sdk.access_token : null,
      verified: !!identity, epoch: CLOUD_SESSION_EPOCH };
  }

  function sameCloudReadContext(context) {
    const now = cloudReadContext();
    return !!context && now.uid === context.uid && now.token === context.token &&
      now.epoch === context.epoch && now.verified === context.verified;
  }

  function cloudReadHeaders(context) {
    const headers = cloudAuthHeaders();
    if (context.verified && context.token) headers.Authorization = "Bearer " + context.token;
    else delete headers.Authorization;
    return headers;
  }
  // Зад.2 / Зад.2.1.2: вычитываем ВСЕ страницы (1000/стр., до 10 страниц = 10k строк)
  // КУРСОРНОЙ пагинацией по уникальному id (order=id.asc + id=gt.<курсор>),
  // а не offset-пагинацией: при записи/удалении строк между страницами offset
  // сдвигает окно (строки пропускаются или дублируются), курсор по стабильному
  // первичному ключу этого не даёт.
  // Возвращаем { rows, complete }:
  //   rows === null  — ошибка запроса (сеть/404/не-массив) ИЛИ смена авторизованной
  //                    сессии на одной из страниц: локальные данные не трогаем
  //   rows === []    — облако пустое (все записи удалены) — легитимный результат
  //   complete === true — увидели всю таблицу (последняя страница < 1000),
  //                      можно удалять устаревшие локальные записи
  async function pullCollectionFromCloud(collectionKey, expectedContext) {
    const context = expectedContext || cloudReadContext();
    function result(rows, complete) {
      return { rows: rows, complete: complete, pullUid: context.uid, readContext: context };
    }
    if (!CLOUD_STATE.enabled || !sameCloudReadContext(context)) return result(null, false);
    if (!context.verified && !CLOUD_PUBLIC_PULL[collectionKey]) return result(null, false);
    const table = CLOUD_PULL_TABLES[collectionKey] || CLOUD_TABLES[collectionKey];
    if (!table) return result(null, false);
    const PAGE = 1000;
    const MAX_PAGES = 10;
    const all = [];
    let cursor = null;
    for (let page = 0; page < MAX_PAGES; page++) {
      if (!sameCloudReadContext(context)) return result(null, false);
      let query = table + "?select=*&order=id.asc&limit=" + PAGE;
      if (cursor) query += "&id=gt." + encodeURIComponent(cursor);
      const response = await cloudFetch(query, { method: "GET", headers: cloudReadHeaders(context) });
      if (!sameCloudReadContext(context) || !response.ok || !Array.isArray(response.body)) return result(null, false);
      const batch = response.body;
      for (const row of batch) {
        // Do not accept a broken cursor or duplicate/out-of-order page.
        if (!row || !row.id || (cursor !== null && String(row.id) <= cursor)) return result(null, false);
        cursor = String(row.id);
        all.push(row);
      }
      if (batch.length < PAGE) return result(all, true);
    }
    return result(all, false);
  }

  // Зад.2: слияние облачных строк в локальный кеш.
  // pull = { rows, complete, pullUid } из pullCollectionFromCloud.
  //   rows === null → ошибка запроса, изменений нет.
  //   pullUid !== текущая сессия → аккаунт сменился во время запроса,
  //                                весь ответ отклоняется (без частичного
  //                                слияния). Проверяется ЖИВАЯ сессия через
  //                                currentAuthUid(), а не кэшированный
  //                                CLOUD_STATE.currentUserId.
  // Слияние — только upsert: добавляет новые строки из облака и обновляет
  // существующие, если remoteTime > localTime. Записи, отсутствующие в ответе
  // Supabase, НЕ удаляются: отсутствие в ответе не является доказательством
  // удаления (RLS может скрывать строки, а ответ может быть неполным).
  function mergeCloudRows(db, collectionKey, pull) {
    if (!pull || pull.rows === null) return false;
    // Смена аккаунта во время запроса: ответ получен для другой сессии —
    // отклоняем его целиком. (pull без pullUid — внешние/тестовые вызовы —
    // проверяются как раньше.)
    if (pull.pullUid !== undefined && pull.pullUid !== currentAuthUid()) return false;
    if (pull.readContext && !sameCloudReadContext(pull.readContext)) return false;
    const rows = pull.rows;
    if (!Array.isArray(rows)) return false;
    const identity = cloudWriteIdentity();
    const local = db[collectionKey];
    if (!Array.isArray(local)) return false;
    let changed = false;
    rows.forEach(function (row) {
      const localId = cloudLocalId(collectionKey, row);
      if (!row || !localId) return;
      rememberCloudId(collectionKey, localId, row.id);
      const index = local.findIndex(function (item) { return item.id === localId; });
      const remoteTime = new Date(row.updated_at || row.created_at || 0).getTime();
      const incoming = fromRow(collectionKey, row);
      const ownProfile = collectionKey === "profiles" && identity &&
        pull.pullUid === identity.uid && row.id === identity.uid && row.user_id === identity.uid;
      if (ownProfile) {
        const artist = (db.artists || []).find(function(a) { return a.authUserId === identity.uid; });
        incoming.authUserId = identity.uid;
        if (artist) incoming.artistId = artist.id;
      }
      const version = cloudVersion(collectionKey, row);
      if (identity && pull.pullUid === identity.uid && version) {
        incoming._cloudVersion = { uid: identity.uid, id: row.id, version: version };
      }
      if (index === -1) {
        local.push(incoming);
        changed = true;
      } else {
        const current = local[index];
        // Preserve pending local edits. Their expected server version is
        // checked before PATCH, so conflicts cannot overwrite newer data.
        if (current._cloudPending || current._cloudUnconfirmed) return;
        const localTime = new Date(current.updatedAt || current.createdAt || 0).getTime();
        if (ownProfile || remoteTime > localTime || (incoming._cloudVersion && incoming._cloudVersion.version.indexOf("snapshot:") === 0 && (!current._cloudVersion || current._cloudVersion.version !== incoming._cloudVersion.version))) {
          local[index] = incoming;
          changed = true;
        } else if (incoming._cloudVersion && remoteTime === localTime &&
            !cloudDiffKeys(cloudWriteData(current), cloudWriteData(incoming)).length) {
          if (JSON.stringify(current._cloudVersion) !== JSON.stringify(incoming._cloudVersion)) {
            current._cloudVersion = incoming._cloudVersion;
            changed = true;
          }
        }
      }
    });
    // Записи, отсутствующие в ответе Supabase, НЕ удаляем: отсутствие в ответе
    // не является доказательством удаления (RLS может скрывать строки, а ответ
    // может быть неполным). Локальные записи сохраняются; удаление происходит
    // только по явной операции пользователя, а не по отсутствию в pull.
    return changed;
  }

  var CLOUD_INIT_JOB = null;
  function initCloudSync() {
    const context = cloudReadContext();
    // Repeated page/auth callbacks for the same session share one initialization.
    if (CLOUD_INIT_JOB && sameCloudReadContext(CLOUD_INIT_JOB.context)) return CLOUD_INIT_JOB.promise;
    const job = { context: context, promise: null };
    job.promise = enqueueCloudSync(function() { return runCloudInit(context); }).finally(function() {
      if (CLOUD_INIT_JOB === job) CLOUD_INIT_JOB = null;
    });
    CLOUD_INIT_JOB = job;
    return job.promise;
  }

  async function runCloudInit(context) {
    if (!sameCloudReadContext(context)) return CLOUD_STATE;
    const cfg = cloudConfig();
    if (!cfg.url || !cfg.key) {
      CLOUD_STATE.ready = false;
      CLOUD_STATE.enabled = false;
      return CLOUD_STATE;
    }
    CLOUD_STATE.ready = true;
    CLOUD_STATE.enabled = true;
    const probe = await cloudFetch("palanart_profiles?select=id&limit=1", { method: "GET", headers: cloudReadHeaders(context) });
    if (!sameCloudReadContext(context)) return CLOUD_STATE;
    if (probe.status === 404 || (probe.body && probe.body.code === "PGRST205")) {
      CLOUD_STATE.enabled = false;
      CLOUD_STATE.lastError = "tables-missing";
      return CLOUD_STATE;
    }
    if (probe.ok) {
      // П.6 ревизия: проба таблиц миграции 2.4 — только при наличии повода
      // (локальные данные в pending-разделах или их облачный id-mapping).
      // Иначе до применения 2.4 каждая загрузка страницы давала бы лишний
      // 404-запрос в консоль. Результат пробы кэшируется на 30 минут.
      if (hasLocalPendingData()) {
        await ensurePendingTables();
      }
      // Сначала pull (заполняем кеш + id-маппинг), затем push локальных изменений.
      // Фиксируем текущий аккаунт для защиты при смене пользователя (Зад.2).
      if (!sameCloudReadContext(context)) return CLOUD_STATE;
      CLOUD_STATE.currentUserId = context.uid;
      await Promise.all(Object.keys(CLOUD_TABLES).map(function (collectionKey) {
        return pullCollectionFromCloud(collectionKey, context).then(function (pull) {
          const db = getDb();
          if (mergeCloudRows(db, collectionKey, pull)) {
            saveDb(db, true);
          }
        }).catch(function () {});
      }));
      if (!sameCloudReadContext(context)) return CLOUD_STATE;
      // The public catalog deliberately has no private columns or version.
      // Retrieve only the verified account's own full profile.
      const identity = cloudWriteIdentity();
      if (identity) {
        const own = await cloudFetch("palanart_profiles?id=eq." + encodeURIComponent(identity.uid) + "&select=*", {
          method: "GET", headers: cloudWriteHeaders(identity)
        });
        if (sameCloudWriteIdentity(identity) && own.ok && Array.isArray(own.body)) {
          const db = getDb();
          const rows = own.body.filter(function(row) { return row.id === identity.uid && row.user_id === identity.uid && row.local_id; });
          if (mergeCloudRows(db, "profiles", { rows: rows, pullUid: identity.uid, complete: false })) saveDb(db, true);
        }
      }
      if (identity && sameCloudReadContext(context) && sameCloudWriteIdentity(identity)) await runCloudPush(identity);
    }
    return CLOUD_STATE;
  }

  function getCloudState() {
    return Object.assign({}, CLOUD_STATE, { configured: Boolean(cloudConfig().url) });
  }

  // ==================== ЗАГРУЗКА МЕДИА В SUPABASE STORAGE (п. 24-25, M9) ====================
  // Файл -> бакет palanart-media (публичный). Если облако недоступно или файл
  // слишком большой — fallback на base64 data URL (как раньше), чтобы форма не ломалась.
  var MEDIA_BUCKET = "palanart-media";
  var MEDIA_MAX_UPLOAD_BYTES = 15 * 1024 * 1024; // 15 МБ в Storage
  var MEDIA_MAX_DATAURL_BYTES = 4 * 1024 * 1024; // 4 МБ в base64 (лимит localStorage)

  function mediaPublicUrl(objectPath) {
    const cfg = cloudConfig();
    if (!cfg.url) return "";
    return cfg.url + "/storage/v1/object/public/" + MEDIA_BUCKET + "/" + objectPath;
  }

  async function uploadMediaToStorage(file, kind) {
    const cfg = cloudConfig();
    if (!cfg.url || !cfg.key) return null;
    // ЕДИНЫЙ путь (п. 5): uploads/{uuid_owner}/{kind}/<ts>-<rand>.<ext>
    // RLS Storage разрешает запись только в каталог uploads/<auth.uid()>/...
    const uid = currentAuthUid();
    if (!uid) return null; // без сессии — fallback на base64
    const ext = (file.name && file.name.split(".").pop()) || "bin";
    const safeExt = String(ext).replace(/[^a-zA-Z0-9]/g, "").slice(0, 10) || "bin";
    const objectPath = "uploads/" + uid + "/" + (kind || "media") + "/" + Date.now() + "-" + Math.random().toString(36).slice(2, 10) + "." + safeExt;
    try {
      const response = await fetch(cfg.url + "/storage/v1/object/" + MEDIA_BUCKET + "/" + objectPath, {
        method: "POST",
        headers: Object.assign({ "Content-Type": file.type || "application/octet-stream" }, cloudAuthHeaders()),
        body: file
      });
      if (response.ok) return mediaPublicUrl(objectPath);
      return null;
    } catch (networkError) {
      return null;
    }
  }

  // Возвращает Promise<string>: публичный URL (если загрузилось в Storage)
  // или data URL (fallback). Для очень больших файлов (>4МБ) без Storage — data URL с пометкой.
  async function uploadMediaFile(file, kind) {
    if (!file) return "";
    if (file.size <= MEDIA_MAX_UPLOAD_BYTES) {
      const url = await uploadMediaToStorage(file, kind);
      if (url) return url;
    }
    // Fallback: base64
    return new Promise(function (resolve) {
      const reader = new FileReader();
      reader.onload = function () { resolve(reader.result); };
      reader.onerror = function () { resolve(""); };
      reader.readAsDataURL(file);
    });
  }

  // ============================================================================
  // ADMIN CLOUD (Supabase) — п. 7: управление профилями, заявками и настройками
  // через рабочую базу вместо localStorage. Права проверяет СЕРВЕР (RLS +
  // is_admin()); клиент лишь отправляет запросы с токеном сессии.
  // ============================================================================

  // Административные права — только через RPC is_admin() (SECURITY DEFINER).
  async function adminRpcIsAdmin() {
    const cfg = cloudConfig();
    if (!cfg.url || !cfg.key) return false;
    try {
      const response = await fetch(cfg.url + "/rest/v1/rpc/is_admin", {
        method: "POST",
        headers: cloudAuthHeaders(),
        body: JSON.stringify({})
      });
      if (!response.ok) return false;
      const body = await response.json();
      return body === true;
    } catch (error) {
      return false;
    }
  }

  async function adminFetchProfiles() {
    const res = await cloudFetch("palanart_profiles?select=*&order=created_at.desc");
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true, rows: Array.isArray(res.body) ? res.body : [] };
  }

  async function adminUpdateProfile(id, patch) {
    const res = await cloudFetch("palanart_profiles?id=eq." + encodeURIComponent(id), {
      method: "PATCH",
      body: JSON.stringify(patch)
    });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true, rows: Array.isArray(res.body) ? res.body : [] };
  }

  async function adminFetchLeads() {
    const res = await cloudFetch("palanart_leads?select=*&order=created_at.desc");
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true, rows: Array.isArray(res.body) ? res.body : [] };
  }

  async function adminUpdateLead(id, patch) {
    const res = await cloudFetch("palanart_leads?id=eq." + encodeURIComponent(id), {
      method: "PATCH",
      body: JSON.stringify(patch)
    });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true, rows: Array.isArray(res.body) ? res.body : [] };
  }

  // Котировки по заявкам (для вкладки «Заявки»).
  async function adminFetchQuotes() {
    const res = await cloudFetch("palanart_quotes?select=*&order=created_at.desc&limit=200");
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true, rows: Array.isArray(res.body) ? res.body : [] };
  }

  // П. 7 аудита UI: реклама, обращения и доска читаются из Supabase напрямую,
  // а не из локального кеша. Строки приводятся к локальному формату через fromRow,
  // чтобы админ-интерфейс (рендер, модерация) получал те же поля, что и раньше.
  async function adminFetchAds() {
    const res = await cloudFetch("palanart_ads?select=*&order=created_at.desc&limit=200");
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    const rows = (Array.isArray(res.body) ? res.body : []).map(function (row) { return fromRow("ads", row); });
    return { ok: true, rows: rows };
  }

  async function adminFetchComplaints() {
    const res = await cloudFetch("palanart_complaints?select=*&order=created_at.desc&limit=200");
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    const rows = (Array.isArray(res.body) ? res.body : []).map(function (row) { return fromRow("complaints", row); });
    return { ok: true, rows: rows };
  }

  async function adminFetchBoardPosts() {
    const res = await cloudFetch("palanart_board_posts?select=*&order=created_at.desc&limit=200");
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    const rows = (Array.isArray(res.body) ? res.body : []).map(function (row) { return fromRow("boardPosts", row); });
    return { ok: true, rows: rows };
  }

  // ==================== ПРЯМЫЕ ЗАПИСИ В SUPABASE: реклама / обращения / доска ====================
  // Эти коллекции читаются напрямую из облака (adminFetch*), поэтому записи тоже идут
  // прямо в БД — без промежуточного локального кеша и без гонки push-синхронизации.
  // Фильтр по local_id: PK (id) — uuid, генерируемый БД; local_id — наш идентификатор.

  async function adminCreateAd(payload) {
    const title = String(payload.title || "").trim();
    if (!title) return { ok: false, message: "Укажите название объявления." };
    const now = new Date();
    const ad = {
      id: newId("ad"),
      title: title,
      text: String(payload.text || "").trim().slice(0, 1000),
      slot: AD_SLOTS.some(function (slot) { return slot.id === payload.slot; }) ? payload.slot : "hero",
      city: String(payload.city || "").trim(),
      imageUrl: String(payload.imageUrl || "").trim(),
      linkUrl: String(payload.linkUrl || "").trim(),
      startDate: payload.startDate || now.toISOString().slice(0, 10),
      endDate: payload.endDate || "",
      status: payload.status || "active",
      views: 0,
      clicks: 0,
      createdAt: now.toISOString(),
      updatedAt: now.toISOString(),
      createdBy: payload.createdBy || "admin"
    };
    const row = toRow("ads", ad, getDb());
    const res = await cloudFetch("palanart_ads?select=local_id,id", { method: "POST", body: JSON.stringify(row) });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    logAdminAction("ad.create", { adId: ad.id, title: ad.title, slot: ad.slot });
    return { ok: true, ad: ad };
  }

  async function adminUpdateAd(id, patch) {
    const res = await cloudFetch("palanart_ads?local_id=eq." + encodeURIComponent(id), {
      method: "PATCH",
      body: JSON.stringify(patch)
    });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    logAdminAction("ad.update", { adId: id, patch: patch });
    return { ok: true };
  }

  async function adminDeleteAd(id) {
    const res = await cloudFetch("palanart_ads?local_id=eq." + encodeURIComponent(id), { method: "DELETE" });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    logAdminAction("ad.delete", { adId: id });
    return { ok: true };
  }

  async function adminCreateComplaint(payload) {
    const subject = String(payload.subject || "").trim();
    const text = String(payload.text || "").trim();
    if (!subject || !text) return { ok: false, message: "Заполните тему и описание обращения." };
    const now = new Date();
    const item = {
      id: newId("cmp"),
      type: payload.type || "error",
      subject: subject.slice(0, 200),
      text: text.slice(0, 3000),
      contact: String(payload.contact || "").trim().slice(0, 200),
      page: String(payload.page || "").slice(0, 300),
      status: "new",
      reply: "",
      createdAt: now.toISOString(),
      updatedAt: now.toISOString()
    };
    const row = toRow("complaints", item, getDb());
    const res = await cloudFetch("palanart_complaints?select=local_id,id", { method: "POST", body: JSON.stringify(row) });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    notify("admin", "all", "Новое обращение: " + item.subject, { complaintId: item.id });
    return { ok: true, complaint: item };
  }

  async function adminUpdateComplaint(id, patch) {
    const res = await cloudFetch("palanart_complaints?local_id=eq." + encodeURIComponent(id), {
      method: "PATCH",
      body: JSON.stringify(patch)
    });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    logAdminAction("complaint.update", { complaintId: id, patch: patch });
    return { ok: true };
  }

  async function adminCreateBoardPost(payload) {
    const uid = currentAuthUid();
    if (!uid) return { ok: false, message: "Войдите, чтобы опубликовать объявление." };
    const now = new Date();
    const item = {
      id: newId("bp"),
      postType: payload.postType || "request",
      title: String(payload.title || "").trim().slice(0, 200),
      description: String(payload.description || "").trim().slice(0, 3000),
      city: String(payload.city || "").trim(),
      eventDate: payload.eventDate || "",
      eventTime: payload.eventTime || "",
      budget: payload.budget != null ? String(payload.budget).trim() : "",
      contactInfo: String(payload.contactInfo || "").trim().slice(0, 300),
      status: "pending",
      replies: [],
      userId: uid,
      authUserId: uid,
      createdAt: now.toISOString(),
      updatedAt: now.toISOString()
    };
    const row = toRow("boardPosts", item, getDb());
    const res = await cloudFetch("palanart_board_posts?select=local_id,id", { method: "POST", body: JSON.stringify(row) });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true, post: item };
  }

  async function adminUpdateBoardPost(id, patch) {
    const res = await cloudFetch("palanart_board_posts?local_id=eq." + encodeURIComponent(id), {
      method: "PATCH",
      body: JSON.stringify(patch)
    });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true };
  }

  async function adminDeleteBoardPost(id) {
    const res = await cloudFetch("palanart_board_posts?local_id=eq." + encodeURIComponent(id), { method: "DELETE" });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    logAdminAction("board.delete", { postId: id });
    return { ok: true };
  }

  async function adminTrackAdEvent(adId, kind) {
    // Счётчики просмотров/переходов — атомарно на сервере (RPC track_ad_event).
    const res = await cloudFetch("rpc/track_ad_event", {
      method: "POST",
      body: JSON.stringify({ ad_id: adId, kind: kind === "click" ? "click" : "view" })
    });
    if (!res.ok && res.status !== 204) {
      // RPC может отсутствовать в старых схемах — не критично, логируем.
      CLOUD_STATE.lastError = "track_ad_event:" + res.status;
    }
    return { ok: res.ok || res.status === 204 };
  }

  // Обёртки для модерации доски (используются admin.html).
  async function adminModerateBoardPost(id, status) {
    return adminUpdateBoardPost(id, { status: status });
  }

  async function adminSetBoardPostExpiry(id, expiresAt) {
    return adminUpdateBoardPost(id, { expires_at: expiresAt || null });
  }

  // Настройки: ключевые пары (key -> jsonb value).
  async function adminFetchSettings() {
    const res = await cloudFetch("palanart_settings?select=key,value,updated_at");
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    const map = {};
    (Array.isArray(res.body) ? res.body : []).forEach(function (row) {
      map[row.key] = row.value;
    });
    return { ok: true, map: map };
  }

  async function adminSaveSetting(key, value) {
    const res = await cloudFetch("palanart_settings", {
      method: "POST",
      headers: Object.assign({}, cloudAuthHeaders(), {
        "Prefer": "resolution=merge-duplicates",
        "Content-Type": "application/json"
      }),
      body: JSON.stringify({ key: key, value: value })
    });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true };
  }

  // П.5: словари (города/категории) синхронизируются с облаком через
  // существующую таблицу palanart_settings (value jsonb) — без изменения схемы.
  async function adminFetchDictionaries() {
    const res = await cloudFetch("palanart_settings?key=in.(dictionaries_cities,dictionaries_categories)");
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    const map = {};
    (Array.isArray(res.body) ? res.body : []).forEach(function (row) {
      if (row && row.key === "dictionaries_cities" && Array.isArray(row.value)) map.cities = row.value;
      if (row && row.key === "dictionaries_categories" && Array.isArray(row.value)) map.categories = row.value;
    });
    return { ok: true, map: map };
  }
  async function adminSaveDictionaries(dictionaries) {
    const cities = (dictionaries && dictionaries.cities) || [];
    const categories = (dictionaries && dictionaries.categories) || [];
    const r1 = await adminSaveSetting("dictionaries_cities", cities);
    if (!r1.ok) return r1;
    const r2 = await adminSaveSetting("dictionaries_categories", categories);
    if (!r2.ok) return r2;
    return { ok: true };
  }

  // Журнал административных действий (п. 60 ТЗ).
  async function adminLogAction(action, entity, entityId, details) {
    const res = await cloudFetch("palanart_admin_actions", {
      method: "POST",
      headers: Object.assign({}, cloudAuthHeaders(), {
        "Prefer": "return=minimal",
        "Content-Type": "application/json"
      }),
      body: JSON.stringify({
        action: action,
        entity: entity || null,
        entity_id: entityId || null,
        details: details || {}
      })
    });
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true };
  }

  async function adminFetchActions(limit) {
    const n = Math.min(Math.max(parseInt(limit, 10) || 50, 1), 200);
    const res = await cloudFetch("palanart_admin_actions?select=*&order=created_at.desc&limit=" + n);
    if (!res.ok) return { ok: false, status: res.status, error: res.body && (res.body.message || res.body.msg) };
    return { ok: true, rows: Array.isArray(res.body) ? res.body : [] };
  }

  window.MarketplaceStore = {
    authProtocolVersion: 2,
    DB_KEY: DB_KEY,
    SESSION_KEY: SESSION_KEY,
    roleLabel: roleLabel,
    categoryLabel: categoryLabel,
    getPlan: getPlan,
    getDb: getDb,
    getSession: getSession,
    getCurrentUser: getCurrentUser,
    getCurrentArtist: getCurrentArtist,
    getCurrentPartner: getCurrentPartner,
    getCurrentAdmin: getCurrentAdmin,
    canUseAdmin: isOwnerAdminOrigin,
    createOwnerAdmin: createOwnerAdmin,
    getSettings: getSettings,
    updateSettings: updateSettings,
    getDictionaries: getDictionaries,
    getCities: getCities,
    registerUser: registerUser,
    loginUser: loginUser,
    registerArtistAccount: registerArtistAccount,
    loginArtist: loginArtist,
    registerPartnerAccount: registerPartnerAccount,
    loginPartner: loginPartner,
    getArtistsForPartner: getArtistsForPartner,
    linkArtistToPartner: linkArtistToPartner,
    unlinkArtistFromPartner: unlinkArtistFromPartner,
    loginAdmin: loginAdmin,
    ensureExternalUserAccount: ensureExternalUserAccount,
    ensureExternalArtistAccount: ensureExternalArtistAccount,
    logout: logout,
    clearExternalSession: clearExternalSession,
    getProfiles: getProfiles,
    getProfileById: getProfileById,
    getProfileRating: getProfileRating,
    getArtistProfile: getArtistProfile,
    createOrUpdateArtistProfile: createOrUpdateArtistProfile,
    updateProfile: updateProfile,
    deleteProfile: deleteProfile,
    createLead: createLead,
    getLeadById: getLeadById,
    getLeadsForUser: getLeadsForUser,
    getLeadsForArtist: getLeadsForArtist,
    updateLeadStatus: updateLeadStatus,
    createQuote: createQuote,
    getQuotesForLead: getQuotesForLead,
    getQuotesForUser: getQuotesForUser,
    getQuotesForArtist: getQuotesForArtist,
    updateQuoteStatus: updateQuoteStatus,
    ensureDealForLead: ensureDealForLead,
    createOrOpenChat: createOrOpenChat,
    getDealsForUser: getDealsForUser,
    getDealsForArtist: getDealsForArtist,
    updateDealStatus: updateDealStatus,
    getChatsForArtist: getChatsForArtist,
    getChatByDealId: getChatByDealId,
    addChatMessage: addChatMessage,
    getOrdersForArtist: getOrdersForArtist,
    updateOrderStatus: updateOrderStatus,
    respondToOrder: respondToOrder,
    createBoardPost: createBoardPost,
    setBoardPostExpiry: setBoardPostExpiry,
    getBoardPosts: getBoardPosts,
    setBoardPostStatus: setBoardPostStatus,
    getBoardPostsForOwner: getBoardPostsForOwner,
    replyToBoardPost: replyToBoardPost,
    createReview: createReview,
    getReviewsForProfile: getReviewsForProfile,
    toggleFeaturedReview: toggleFeaturedReview,
    toggleFavoriteProfile: toggleFavoriteProfile,
    toggleCompareProfile: toggleCompareProfile,
    getFavoriteProfiles: getFavoriteProfiles,
    getCompareProfiles: getCompareProfiles,
    createRelease: createRelease,
    updateReleaseStatus: updateReleaseStatus,
    getReleasesForArtist: getReleasesForArtist,
    getReleasesForPartner: getReleasesForPartner,
    createRoyaltyReport: createRoyaltyReport,
    getRoyaltyReportsForArtist: getRoyaltyReportsForArtist,
    getRoyaltyReportsForPartner: getRoyaltyReportsForPartner,
    createLedgerEntry: createLedgerEntry,
    getLedgerEntriesForArtist: getLedgerEntriesForArtist,
    getLedgerEntriesForPartner: getLedgerEntriesForPartner,
    getBalanceForArtist: getBalanceForArtist,
    getBalanceForPartner: getBalanceForPartner,
    createPayoutRequest: createPayoutRequest,
    getPayoutRequestsForArtist: getPayoutRequestsForArtist,
    getPayoutRequestsForPartner: getPayoutRequestsForPartner,
    updatePayoutRequestStatus: updatePayoutRequestStatus,
    createTicket: createTicket,
    updateTicketStatus: updateTicketStatus,
    getTicketsForOwner: getTicketsForOwner,
    getDocumentsForOwner: getDocumentsForOwner,
    createStudioBooking: createStudioBooking,
    getStudioServices: getStudioServices,
    getStudioBookingsForCustomer: getStudioBookingsForCustomer,
    updateStudioBookingStatus: updateStudioBookingStatus,
    getStats: getStats,
    resetDb: resetDb,
    // Notifications
    notify: notify,
    getNotificationsForOwner: getNotificationsForOwner,
    getUnreadNotificationCount: getUnreadNotificationCount,
    markNotificationsRead: markNotificationsRead,
    // Ads
    AD_SLOTS: AD_SLOTS,
    createAd: createAd,
    updateAd: updateAd,
    deleteAd: deleteAd,
    getAds: getAds,
    getActiveAds: getActiveAds,
    trackAdEvent: trackAdEvent,
    // Complaints
    createComplaint: createComplaint,
    getComplaints: getComplaints,
    updateComplaintStatus: updateComplaintStatus,
    // Admin log
    logAdminAction: logAdminAction,
    getAdminActions: getAdminActions,
    // Block accounts
    setAccountBlocked: setAccountBlocked,
    // Dictionaries management
    addCity: addCity,
    removeCity: removeCity,
    addCategory: addCategory,
    updateCategory: updateCategory,
    removeCategory: removeCategory,
    // Cloud sync
    initCloudSync: initCloudSync,
    getCloudState: getCloudState,
    cloudState: CLOUD_STATE,
    mergeCloudRows: mergeCloudRows,
    pullCollectionFromCloud: pullCollectionFromCloud,
    syncCollectionToCloud: syncCollectionToCloud,
    uploadMediaFile: uploadMediaFile,
    mediaPublicUrl: mediaPublicUrl,
    // Admin cloud (Supabase) — п. 7
    adminGetSession: adminGetSession,
    adminSignOut: adminSignOut,
    adminRpcIsAdmin: adminRpcIsAdmin,
    adminFetchProfiles: adminFetchProfiles,
    adminUpdateProfile: adminUpdateProfile,
    adminFetchLeads: adminFetchLeads,
    adminUpdateLead: adminUpdateLead,
    adminFetchQuotes: adminFetchQuotes,
    // П.7: реклама / обращения / доска — прямое чтение и запись в Supabase.
    adminFetchAds: adminFetchAds,
    adminCreateAd: adminCreateAd,
    adminUpdateAd: adminUpdateAd,
    adminDeleteAd: adminDeleteAd,
    adminTrackAdEvent: adminTrackAdEvent,
    adminFetchComplaints: adminFetchComplaints,
    adminCreateComplaint: adminCreateComplaint,
    adminUpdateComplaint: adminUpdateComplaint,
    adminFetchBoardPosts: adminFetchBoardPosts,
    adminCreateBoardPost: adminCreateBoardPost,
    adminUpdateBoardPost: adminUpdateBoardPost,
    adminDeleteBoardPost: adminDeleteBoardPost,
    adminModerateBoardPost: adminModerateBoardPost,
    adminSetBoardPostExpiry: adminSetBoardPostExpiry,
    adminFetchSettings: adminFetchSettings,
    adminSaveSetting: adminSaveSetting,
    adminFetchDictionaries: adminFetchDictionaries,
    adminSaveDictionaries: adminSaveDictionaries,
    cloudUpsertItem: cloudUpsertItem,
    adminLogAction: adminLogAction,
    adminFetchActions: adminFetchActions
  };

  // Auto-start cloud sync on load (no-op if tables not created yet).
  if (typeof window !== "undefined") {
    if (document.readyState === "loading") {
      document.addEventListener("DOMContentLoaded", function () { initCloudSync(); });
    } else {
      initCloudSync();
    }
  }
})();

