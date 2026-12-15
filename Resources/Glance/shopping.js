// shopping.js — the shared shopping list and recipe book, on BOTH dashboards.
//
// ONE card (#sh-list — one card to run down in the shop), painted from
// shopping-list's /events stream (Resources/Shopping-List/shopping-list.py,
// :9558), with three tabs across its top (a swipe on a phone moves between
// them; the tab lasts for the browser tab, so a fresh look starts on List):
//
//   List         a "Shopping" heading with a trolley, and under it the
//                trolley bar (how far through the shop), an add box (a
//                comma adds several — "milk, eggs, 2 onions"), then the list
//                grouped by aisle in the order you walk a supermarket, ticked
//                things sinking into "In the trolley", ⋯ on a row for its
//                sheet, ⚑ on a row asked for twice, Undo after anything that
//                removes
//   Pantry       (#sh-usuals) the things you keep in, in groups you make, each
//                with its usual amount — + puts it on the list
//   Recipes      (#sh-recipes) a tile per meal: tap one, untick what you've
//                already got, "Add 7 to the list"; ingredients you usually
//                have (spices) start unticked
//
// Loaded from document.head with
//   <script src="/assets/shopping.js?v=…" data-api-port="9558" data-who="Rock" defer></script>     (admin)
//   <script src="/assets/shopping.js?v=…" data-api="/shop-api" data-who="Kit-Kat" defer></script>  (MarsBar)
// data-who is the name stamped on what this dashboard adds; the OTHER
// dashboard shows it on the row, so each of you can see what the other put on.
//
// ── Instant ─────────────────────────────────────────────────────────────────
// Every tap changes the screen first and asks the server second. The server's
// state (`srv`) is never edited; what is drawn is srv with the queue of not-
// yet-confirmed changes replayed on top (`current()`). A snapshot from the
// stream that predates a change therefore can't undo it on screen, and a
// change the server refused simply drops out of the queue and the row goes
// back. Changes are sent one at a time, in order (an add, then ticking that
// same item, must arrive in that order). If the network is gone — a phone in
// a supermarket — they wait and are retried with backoff, and the footer says
// so; the server's writes are idempotent (see its header) so a retry that
// had in fact arrived does nothing twice.
//
// ⚠ Glance replaces HTMLElement.prototype.animate (Claude/marsbar.md →
// The garden); the row animations call Element.prototype.animate.
(function () {
  "use strict";
  var D = window.Dash;
  if (!D) return;
  var esc = D.esc;
  var me = document.currentScript, cfg = (me && me.dataset) || {};
  var API = cfg.api || D.api(cfg.apiPort || "9558");
  var WHO = (cfg.who || "").slice(0, 20);
  var CALM = !!(window.matchMedia && matchMedia("(prefers-reduced-motion: reduce)").matches);

  // ── Aisles, in the order a shop is walked ─────────────────────────────────
  // The ids are what the server stores (it accepts any [a-z]{1,12}; an id this
  // file doesn't know is drawn under Other).
  var AISLES = [
    ["produce", "🥬", "Fruit & veg"],
    ["bakery", "🍞", "Bakery"],
    ["meat", "🥩", "Meat & fish"],
    ["dairy", "🧀", "Dairy & chilled"],
    ["pantry", "🥫", "Tins & dry goods"],   // id stays "pantry"; the label can't clash with the Pantry tab
    ["frozen", "🧊", "Frozen"],
    ["snacks", "🍫", "Snacks & treats"],
    ["drinks", "🥤", "Drinks"],
    ["household", "🧻", "Household"],
    ["personal", "🧴", "Health & beauty"],
    ["pets", "🐾", "Pets"],
    ["other", "🛒", "Other"]
  ];
  var AISLE = {};
  AISLES.forEach(function (a, i) { AISLE[a[0]] = { i: i, icon: a[1], label: a[2] }; });
  function aisleOf(cat) { return AISLE[cat] ? cat : "other"; }
  // …or the order of YOUR shop (Kit-Kat, 2026-12-11): the server keeps one
  // order for both phones (s.aisles, aisles/order). Aisles it doesn't name
  // keep their usual place after it, so an aisle added here later still shows.
  function aisleList(s) {
    var seen = {}, out = [];
    ((s && s.aisles) || []).forEach(function (c) { if (AISLE[c] && !seen[c]) { seen[c] = 1; out.push(AISLES[AISLE[c].i]); } });
    AISLES.forEach(function (a) { if (!seen[a[0]]) out.push(a); });
    return out;
  }
  var RANK = {};   // aisle → its place in that order; set on every render
  function ranks(s) { RANK = {}; aisleList(s).forEach(function (a, i) { RANK[a[0]] = i; }); }

  // Which aisle a name belongs in: the aisle it was last filed under (someone
  // may have moved it — that's remembered on the server), then a phrase, then
  // the LAST word that means something ("chicken stock" is stock, "frozen
  // peas" is frozen). Singular forms; plurals are folded before looking up.
  var WORDS = {
    produce: "apple banana orange mandarin lemon lime avocado tomato potato onion shallot garlic ginger carrot celery " +
      "capsicum pepper broccoli broccolini cauliflower cabbage lettuce spinach kale rocket cucumber zucchini eggplant " +
      "mushroom pumpkin corn bean pea chilli chili coriander cilantro parsley basil mint dill rosemary thyme sage chive " +
      "leek beetroot radish asparagus berry strawberry blueberry raspberry grape melon watermelon rockmelon pineapple " +
      "mango kiwi kiwifruit pear peach plum nectarine cherry apricot fig salad fruit veg vegetable veggie sprout choy " +
      "lemongrass fennel herb snowpea sweetcorn turnip parsnip silverbeet cob",
    bakery: "bread loaf roll bun wrap tortilla pita naan bagel croissant muffin crumpet baguette sourdough brioche cake " +
      "scroll donut doughnut focaccia ciabatta",
    meat: "chicken beef mince pork lamb steak sausage snag bacon ham salami prosciutto turkey fish salmon prawn shrimp " +
      "barramundi snapper cod fillet thigh breast drumstick wing chorizo meatball schnitzel rib roast duck veal brisket " +
      "patty kangaroo mussel calamari squid rissole",
    dairy: "milk cheese butter yoghurt yogurt cream egg feta parmesan parmigiano mozzarella cheddar ricotta haloumi " +
      "halloumi brie camembert custard margarine tofu hummus dip tzatziki gnocchi",
    pantry: "rice pasta spaghetti penne fettuccine linguine lasagne macaroni risoni noodle flour sugar oil salt spice cumin " +
      "paprika turmeric cinnamon oregano nutmeg stock broth sauce passata paste lentil chickpea cereal oat muesli granola " +
      "honey jam vegemite nutella mayo mayonnaise mustard vinegar ketchup curry cornflour cornstarch powder yeast vanilla cocoa cayenne " +
      "breadcrumb panko couscous quinoa tuna sardine soup gravy seed sesame tahini salsa seasoning syrup sriracha pickle " +
      "olive caper peppercorn bicarb",
    frozen: "icecream gelato pizza dumpling nugget",
    snacks: "chip crisp chocolate choc lolly lollie biscuit cookie popcorn nut almond cashew peanut cracker bar pretzel " +
      "licorice tim",
    drinks: "water juice soda coke cola lemonade beer wine cider coffee tea kombucha cordial softdrink milo",
    household: "toilet tissue towel detergent dishwashing laundry foil sponge bleach spray cleaner battery bulb candle " +
      "napkin softener glad",
    personal: "shampoo conditioner soap toothpaste toothbrush deodorant razor tampon sunscreen moisturiser moisturizer " +
      "panadol paracetamol ibuprofen nurofen floss vitamin plaster bandaid lotion balm",
    pets: "cat dog kitty litter pet"
  };
  var PHRASES = [
    ["peanut butter", "pantry"], ["coconut milk", "pantry"], ["coconut cream", "pantry"], ["sour cream", "dairy"],
    ["cream cheese", "dairy"], ["ice cream", "frozen"], ["baked bean", "pantry"], ["kidney bean", "pantry"],
    ["black bean", "pantry"], ["butter bean", "pantry"], ["cannellini", "pantry"], ["chopped tomato", "pantry"],
    ["diced tomato", "pantry"], ["crushed tomato", "pantry"], ["tinned tomato", "pantry"], ["canned tomato", "pantry"],
    ["tomato paste", "pantry"], ["tomato puree", "pantry"], ["sun dried", "pantry"], ["black pepper", "pantry"],
    ["white pepper", "pantry"], ["chilli flake", "pantry"], ["chili flake", "pantry"], ["lemon juice", "pantry"],
    ["lime juice", "pantry"], ["rice paper", "pantry"], ["taco shell", "pantry"], ["stock cube", "pantry"],
    ["maple syrup", "pantry"], ["puff pastry", "frozen"], ["shortcrust", "frozen"], ["fish finger", "frozen"],
    ["hash brown", "frozen"], ["hot chip", "frozen"], ["garlic bread", "frozen"], ["frozen", "frozen"],
    ["toilet paper", "household"], ["paper towel", "household"], ["baking paper", "household"],
    ["cling wrap", "household"], ["glad wrap", "household"], ["bin bag", "household"], ["bin liner", "household"],
    ["tin foil", "household"], ["dishwasher", "household"], ["washing up", "household"],
    ["washing powder", "household"], ["hand wash", "personal"], ["body wash", "personal"], ["face wash", "personal"],
    ["cotton bud", "personal"], ["energy drink", "drinks"], ["soft drink", "drinks"], ["sparkling water", "drinks"],
    ["spring onion", "produce"], ["cat food", "pets"], ["dog food", "pets"], ["salt and pepper", "pantry"],
    ["cayenne", "pantry"], ["bell pepper", "produce"], ["water chestnut", "pantry"]
  ];
  // The same as the server's key(): case, spacing and a plural ending don't
  // make a different thing. ⚠ Keep in step with shopping-list.py.
  function key(name) {
    var k = String(name || "").toLowerCase().replace(/\s+/g, " ").replace(/^[ .,;:!-]+|[ .,;:!-]+$/g, "");
    if (k.length > 4 && /ies$/.test(k)) return k.slice(0, -3) + "y";
    if (k.length > 4 && /oes$/.test(k)) return k.slice(0, -2);
    if (k.length > 3 && /s$/.test(k) && !/(ss|us|is)$/.test(k)) return k.slice(0, -1);
    return k;
  }
  var KW = {};
  Object.keys(WORDS).forEach(function (cat) { WORDS[cat].split(" ").forEach(function (w) { if (w) KW[key(w)] = cat; }); });

  var hist = {}; // key → { name, cat, n, at }, from the latest snapshot
  function categorise(name) {
    var k = key(name), h = hist[k];
    if (h && h.cat && h.cat !== "other") return h.cat;
    var padded = " " + k + " ";
    for (var i = 0; i < PHRASES.length; i++) if (padded.indexOf(" " + PHRASES[i][0]) >= 0) return PHRASES[i][1];
    var words = k.split(/[^a-z]+/).filter(Boolean);
    for (var j = words.length - 1; j >= 0; j--) { var c = KW[key(words[j])]; if (c) return c; }
    return "other";
  }

  // ── "500g beef mince", "2 onions", "milk x2", "eggs (dozen)", "Milk 2L" ───
  var UNIT = "kg|g|gm|grams?|mg|l|ml|litres?|liters?|lbs?|pounds?|oz|ounces?|tins?|cans?|cups?|tbsp|tsp|tablespoons?|teaspoons?|packs?|" +
    "packets?|pkts?|bunch(?:es)?|cloves?|heads?|bags?|bottles?|jars?|loaf|loaves|slices?|dozen|doz|pieces?|pcs|rolls?|" +
    "sticks?|sprigs?|handfuls?|pinch(?:es)?|punnets?|fillets?|cartons?|box(?:es)?|blocks?|sachets?|stalks?|tubs?|cobs?|" +
    "rashers?|sheets?";
  // A fraction first: tried after a plain number, "1/2" would stop at the "1".
  var NUM = "(?:\\d+\\/\\d+|\\d+(?:[.,]\\d+)?|[½¼¾⅓⅔])(?:\\s*(?:-|–|to)\\s*\\d+(?:[.,]\\d+)?)?";
  // The (?![a-z]) belongs to the unit: "4 grapes" is not 4 g of rapes. Outside
  // the group it would also veto "2 bananas" (no unit) and send it to the name.
  var LEAD = new RegExp("^(" + NUM + ")(\\s*)(?:(" + UNIT + ")(?![a-z]))?\\.?\\s*(?:x\\s+)?(?:of\\s+)?(.+)$", "i");
  var TRAIL = new RegExp("^(.+?)\\s*(?:[x×]\\s*(\\d+)|\\(([^()]{1,20})\\)|\\s(\\d+(?:[.,]\\d+)?\\s*(?:" + UNIT + ")))$", "i");
  function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1); }
  // Recipe sites write "1 1/4 cups (300 ml) heavy cream, divided", "2 Tbsp
  // olive oil", "1 pinch each salt and pepper", "8 6-inch tortillas". So:
  // fractions become decimals; a metric amount in brackets wins over cups, and
  // a cup of something liquid becomes mL; a spoon/pinch of something is what
  // the recipe USES, not what you buy — `kitchen`, no amount (a recipe marks it
  // "usually have"). With `recipe`, the rest of the line is cut down to the
  // thing you buy: no brackets, no ", sliced", no "fresh chopped". The add box
  // keeps what was typed ("Fresh pasta" is not "Pasta").
  var FRAC = { "½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1 / 3, "⅔": 2 / 3, "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875 };
  function normNum(s) {
    return s.replace(/(\d+)\s+(\d+)\/(\d+)(?!\d)/g, function (m, a, b, c) { return +c ? num(+a + b / c) : m; })
      .replace(/(\d+)\s*([½¼¾⅓⅔⅛⅜⅝⅞])/g, function (m, a, f) { return num(+a + FRAC[f]); })
      .replace(/(^|[^\d.\/])(\d+)\/(\d+)(?!\d)/g, function (m, p, b, c) { return +c ? p + num(b / c) : m; })
      .replace(/[½¼¾⅓⅔⅛⅜⅝⅞]/g, function (f) { return num(FRAC[f]); });
  }
  var BRACKET = new RegExp("^(?:" + NUM + ")\\s*(?:(?:" + UNIT + ")s?)?$|^(?:a\\s+)?(?:dozen|doz)$", "i");
  var SPOON = /^(?:tbsp|tbs|tbl|tablespoons?|tsp|teaspoons?|pinch(?:es)?|dash(?:es)?|drops?)$/i;
  var LIQUID = /\b(?:broth|stock|milk|water|cream|juice|wine|passata)\b/i;
  var PREP = /^(?:fresh(?:ly)?|chopped|finely|roughly|thinly|diced|minced|sliced|grated|crushed|shredded|peeled|large|small|medium|boneless|skinless|dry|uncooked|ripe|packed|heaped|level|toasted|about|approx\.?|around|each|\d+(?:\.\d+)?(?:-|\s)?(?:inch|in|cm))\s+/i;
  function parse(line, recipe) {
    line = normNum(String(line || "").replace(/^[\s•*·–-]+/, "")).replace(/\s+/g, " ").trim();
    if (!line) return null;
    var metric = "", pm = /\((?:about |approx\.? |~ ?)?(\d+(?:\.\d+)?)\s*(ml|l|g|kg)\)/i.exec(line);
    if (pm) metric = pm[1] + pm[2];
    var bare = line.replace(/\([^()]*\)/g, " ").replace(/\s+/g, " ").trim();
    var qty = "", unit = "", n = "", name = bare, kitchen = false, m = LEAD.exec(bare);
    // "7up": a number glued to a word that isn't a unit is part of the name.
    if (m && (m[2] || m[3])) { n = m[1]; unit = m[3] || ""; qty = n + (unit ? m[2].replace(/\s+/g, " ") + unit : ""); name = m[4]; }
    // "eggs (dozen)", "milk (2L)" — but "(optional)" or "(boiled 3 min)" isn't an amount
    else if ((m = TRAIL.exec(line)) && (!m[3] || BRACKET.test(m[3].trim()))) { name = m[1]; qty = m[2] || m[3] || m[4] || ""; }
    if (unit && SPOON.test(unit)) { kitchen = true; qty = ""; }
    else if (unit && /^cups?$/i.test(unit)) {
      // a cup of milk is 250mL; a cup of sour cream or cheese is "get some"
      var c = parseFloat(n);
      qty = metric || (c && LIQUID.test(name) && !/sour cream/i.test(name) ? Math.max(5, Math.round(c * 250 / 5) * 5) + "mL" : "");
    } else if (unit && /^(?:lbs?|pounds?|oz|ounces?)$/i.test(unit)) {
      // shops here sell grams: 1 lb → 450g, 8 oz → 250g (or the recipe's own)
      var w = parseFloat(n) * (/^o/i.test(unit) ? 28.35 : 453.6);
      qty = metric || (w ? (w < 100 ? Math.round(w / 10) * 10 : Math.round(w / 50) * 50) + "g" : "");
    }
    if (recipe) {
      name = name.replace(/\s*,.*$/, "");
      for (var i = 0; i < 4 && PREP.test(name); i++) name = name.replace(PREP, "");
      name = name.replace(/^of\s+/i, "");
    }
    name = name.replace(/^[\s,;:-]+|[\s,;:-]+$/g, "");
    if (!name) return null;
    return { name: cap(name).slice(0, 80), qty: tidyQty(qty).slice(0, 24), kitchen: kitchen };
  }
  // Things that keep for months and are in the cupboard already — a recipe
  // marks them "usually have" so shopping for it leaves them off. Not bell
  // peppers, sugar snap peas or water chestnuts.
  var LONG_LIFE = new RegExp("\\b(?:oil|salt|pepper(?:corns?)?|sugar|flour|corn ?(?:starch|flour)|vinegar|(?:soy|fish|oyster|hoisin|worcestershire) sauce|" +
    "worcestershire|sriracha|stock cubes?|bouillon|baking (?:powder|soda)|bicarb(?:onate)?(?: of)?(?: soda)?|vanilla|honey|sesame seeds?|spices?|" +
    "seasoning|paprika|cumin|turmeric|cinnamon|nutmeg|cayenne|garam masala|(?:chill?i|curry|onion|garlic|ginger) powder|chill?i flakes|" +
    "mixed herbs|dried (?:oregano|basil|thyme|rosemary|parsley|herbs)|oregano|bay lea(?:f|ves)|water)\\b", "i");
  function longLife(name) {
    var t = String(name || "").toLowerCase();
    return !/bell pepper|capsicum|sweet pepper|sugar snap|water chestnut/.test(t) && LONG_LIFE.test(t);
  }
  // The add box takes several at once: "milk, eggs, 2 onions".
  function parseMany(text) { return String(text || "").split(/[,;\n]/).map(parse).filter(Boolean); }

  // ── Quantities: a number and a unit, so − and + know how to step them ─────
  // Metric is written the Australian-label way and tight — 300mL, 2L, 500g,
  // 1.5kg — and rolls over at 1000 (900mL + 100 = 1L; 1L − 0.5 = 500mL). Word
  // units take a space and a plural ("2 tins"). Anything else ("2 cloves",
  // "2-3", "a handful") is kept exactly as written.
  // ⚠ shopping-list.py's merge_qty knows the same metric units — keep in step.
  var METRIC = { g: "g", gm: "g", gms: "g", gram: "g", grams: "g", kg: "kg", kgs: "kg", kilo: "kg", kilos: "kg",
    ml: "mL", millilitre: "mL", millilitres: "mL", milliliter: "mL", milliliters: "mL",
    l: "L", lt: "L", ltr: "L", litre: "L", litres: "L", liter: "L", liters: "L" };
  var WORDU = {}, PLURAL = {};
  [["pack", "packs", "packet", "packets", "pkt", "pkts"], ["tin", "tins"], ["can", "cans"], ["bottle", "bottles"],
    ["bunch", "bunches"], ["jar", "jars"], ["bag", "bags"], ["punnet", "punnets"], ["carton", "cartons"], ["tub", "tubs"],
    ["box", "boxes"], ["block", "blocks"], ["loaf", "loaves"], ["dozen", "dozen"]].forEach(function (w) {
    w.forEach(function (f) { WORDU[f] = w[0]; });
    PLURAL[w[0]] = w[1];
  });
  // The unit chips in a row's editor (a unit already on the item that isn't
  // here — "cloves" — is shown as an extra chip).
  var UNITS = [["", "each"], ["g", "g"], ["kg", "kg"], ["mL", "mL"], ["L", "L"],
    ["pack", "pack"], ["tin", "tin"], ["bottle", "bottle"], ["jar", "jar"], ["bunch", "bunch"], ["dozen", "dozen"]];
  function frac(t) {
    return t === "½" ? 0.5 : t === "¼" ? 0.25 : t === "¾" ? 0.75 :
      t.indexOf("/") > 0 ? +t.split("/")[0] / +t.split("/")[1] : parseFloat(t.replace(",", "."));
  }
  function num(n) { return String(Math.round(n * 100) / 100); }
  function parseQty(q) {
    var s = String(q || "").trim(), m;
    if (!s) return { n: null, u: "" };
    m = /^(\d+(?:[.,]\d+)?|\d+\/\d+|[½¼¾])\s*([a-z]+)?\.?$/i.exec(s);
    if (!m) return { n: null, u: "", raw: s };
    var n = frac(m[1]), w = (m[2] || "").toLowerCase();
    if (!w) return { n: n, u: "" };
    if (METRIC[w]) return { n: n, u: METRIC[w] };
    if (WORDU[w]) return { n: n, u: WORDU[w] };
    return { n: n, u: m[2], other: true };
  }
  function fmtQty(n, u) {
    if (!u) return num(n);
    if (u === "g" || u === "kg" || u === "mL" || u === "L") return num(n) + u;
    if (PLURAL[u]) return num(n) + " " + (n === 1 ? u : PLURAL[u]);
    // a unit we don't know: "1 clove" / "2 cloves", by its last letter
    var one = u.length > 3 && /s$/i.test(u) ? u.slice(0, -1) : u;
    return num(n) + " " + (n === 1 ? one : /s$/i.test(u) ? u : u + "s");
  }
  // "300ml" → "300mL", "2 litres" → "2L", "3 tin" → "3 tins"; anything without
  // a leading number ("dozen", "a few") is left as it was typed.
  function tidyQty(q) {
    var p = parseQty(q);
    return p.n != null && !p.other ? fmtQty(p.n, p.u) : String(q || "").trim();
  }
  // One − or + step, or null when there's nowhere to go (the bottom, or a
  // quantity like "2-3" that isn't a number). Absolute values, never deltas:
  // the server's writes must stay idempotent (see its header).
  // Steps land on the step's own grid, so an odd amount comes back to round
  // numbers: 330mL + → 350mL, 950g + → 1kg, 1.2L + → 1.5L.
  function snap(n, step, dir) {
    var k = n / step, e = 1e-9;
    return (dir > 0 ? Math.floor(k + e) + 1 : Math.ceil(k - e) - 1) * step;
  }
  function stepQty(q, dir) {
    var p = parseQty(q), n = p.n, u = p.u, next;
    if (n == null) return p.raw ? null : dir > 0 ? "2" : null; // no quantity = one
    if (u === "g" || u === "mL") {
      next = snap(n, dir > 0 ? (n < 500 ? 50 : 100) : (n <= 500 ? 50 : 100), dir);
      if (next >= 1000) return fmtQty(next / 1000, u === "g" ? "kg" : "L");
      if (next < 50) return null;
      return fmtQty(next, u);
    }
    if (u === "kg" || u === "L") {
      next = snap(n, 0.5, dir);
      if (next < 1) return next <= 0 ? null : fmtQty(next * 1000, u === "kg" ? "g" : "mL");
      return fmtQty(next, u);
    }
    next = snap(n, 1, dir);
    return next < 1 ? null : fmtQty(next, u);
  }
  // Two requests for one thing, added — the server's add_up/merge_qty, for the
  // instant answer on screen (its reply has the final word). An empty amount is
  // one of the thing ("" + "" = "2"); against a measure the measure stands
  // ("" + "300mL" = "300mL"). null = something odd ("2 + 1 bunch"): leave it
  // to the server.
  var DIM = { g: ["g", 1], kg: ["g", 1000], mL: ["mL", 1], L: ["mL", 1000] };
  function addUp(a, b) {
    var pa = parseQty(a), pb = parseQty(b);
    if (!a && pb.n != null && pb.u) return b;
    if (!b && pa.n != null && pa.u) return a;
    pa = parseQty(a || "1"); pb = parseQty(b || "1");
    if (pa.n == null || pb.n == null || pa.other || pb.other) return null;
    var da = DIM[pa.u], db = DIM[pb.u];
    if (da && db && da[0] === db[0]) {
      var t = pa.n * da[1] + pb.n * db[1];
      return t >= 1000 ? fmtQty(t / 1000, da[0] === "g" ? "kg" : "L") : fmtQty(t, da[0]);
    }
    return pa.u === pb.u ? fmtQty(pa.n + pb.n, pa.u) : null;
  }
  // Where a unit chip is first tapped on an item with no amount yet.
  function startQty(u) {
    return u === "g" || u === "mL" ? fmtQty(100, u) : u ? fmtQty(1, u) : "2";
  }

  // ── ids (the server accepts [a-z0-9]{6,16}; ours are 10) ─────────────────
  function rid() {
    var a = new Uint8Array(8), s = "";
    (window.crypto || window.msCrypto).getRandomValues(a);
    for (var i = 0; i < 8; i++) s += (a[i] % 36).toString(36);
    return s + ("0" + (Date.now() % 1296).toString(36)).slice(-2);
  }
  function now() { return Math.floor(Date.now() / 1000); }
  function byId(s, id) { for (var i = 0; i < s.items.length; i++) if (s.items[i].id === id) return s.items[i]; return null; }
  function onList(s, name) {
    var k = key(name);
    for (var i = 0; i < s.items.length; i++) if (!s.items[i].done && key(s.items[i].name) === k) return s.items[i];
    return null;
  }

  // ── state: the server's, plus our unconfirmed changes on top ─────────────
  var srv = null, queue = [], busy = false, retryT = null, backoff = 1000, offline = false, queued = false;
  var ui = { typed: "", find: "", got: true, clearArm: 0, step: null, stepT: null,
    open: null,                                                    // the list row whose requests are showing
    tab: "list",                                                   // list | pantry | recipes
    uEdit: false, uGroup: "all", uJust: {},                        // the pantry
    addTouched: false, addCat: "" };                               // the add box's details
  try {
    ui.got = localStorage.getItem("sh-got") !== "closed";
    ui.uGroup = localStorage.getItem("sh-usual-group") || "all";
    // The tab lasts for this browser tab only: a fresh look at the dashboard
    // (the one you open in the shop) always starts on the list.
    var t0 = sessionStorage.getItem("sh-tab");
    if (t0 === "pantry" || t0 === "recipes") ui.tab = t0;
  } catch (_) {}

  function take(s) {
    if (!s || !s.items) return;
    if (srv && s.sid === srv.sid && s.v < srv.v) return; // older than what we have
    srv = s;
    hist = {};
    (s.history || []).forEach(function (h) { hist[key(h[0])] = { name: h[0], cat: h[1], n: h[2], at: h[3] }; });
    refresh();
  }
  function current() {
    if (!srv) return null;
    var s = { sid: srv.sid, v: srv.v, recipes: srv.recipes, staples: srv.staples || [], history: srv.history,
      groups: (srv.groups || []).map(function (g) { return Object.assign({}, g); }),
      aisles: (srv.aisles || []).slice(),
      shops: (srv.shops || []).map(function (x) { return Object.assign({}, x, { order: (x.order || []).slice() }); }),
      shop: srv.shop || "",
      spots: Object.assign({}, srv.spots || {}),
      items: srv.items.map(function (i) { return Object.assign({}, i); }) };
    queue.forEach(function (o) { if (o.apply) { try { o.apply(s); } catch (_) { /* a stale change: skip it */ } } });
    return s;
  }

  function send(path, body, apply, done) {
    // A run of − / + taps on one item becomes ONE edit, not one each: an edit
    // still waiting in the queue (not the one already on the wire) for the
    // same item just takes the newer values.
    var last = queue[queue.length - 1];
    if (path === "items/edit" && last && last.path === path && last.body.id === body.id &&
        !(busy && last === queue[0]) && !last.done && !done) {
      Object.assign(last.body, body);
      var before = last.apply;
      last.apply = function (s) { before(s); apply(s); };
      refresh();
      return;
    }
    queue.push({ path: path, body: body, apply: apply, done: done });
    refresh();
    pump();
  }
  function pump() {
    if (busy || retryT || !queue.length) return;
    busy = true;
    var o = queue[0];
    fetch(API + "/" + o.path, {
      method: "POST",
      headers: { "X-Dash": "1", "Content-Type": "application/json" },
      body: JSON.stringify(o.body)
    }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) { j._status = r.status; return j; });
    }).then(function (j) {
      busy = false;
      // 5xx: the server (or the serve proxy in front of it) is down or
      // restarting — the change is still wanted, so it waits.
      if (j._status >= 500) { later(); return; }
      queue.shift();
      offline = false; backoff = 1000;
      if (j.state) take(j.state);
      if (!j.ok) say(j.error || "That didn't work", { bad: true });
      if (o.done) o.done(j);
      refresh();
      pump();
    }, function () { busy = false; later(); });
  }
  function later() {
    offline = true;
    refresh();
    retryT = setTimeout(function () { retryT = null; pump(); }, backoff);
    backoff = Math.min(backoff * 2, 15000);
  }
  function kick() { if (retryT) { clearTimeout(retryT); retryT = null; } pump(); }
  window.addEventListener("online", kick);

  // ── the changes ──────────────────────────────────────────────────────────
  function addItems(entries, extra) {
    extra = extra || {};
    var t = now();
    entries = entries.map(function (e) {
      return { id: rid(), name: e.name, qty: e.qty || "", cat: e.cat || categorise(e.name), from: extra.from || "" };
    });
    var s = current(), fresh = [], dup = [], asks = [];
    entries.forEach(function (e) {
      var on = onList(s, e.name);
      if (on) { dup.push(on.id); asks.push({ item: on.id, part: e.id, name: on.name }); } else fresh.push(e.id);
    });
    var body = { items: entries, by: WHO };
    // A recipe's add is one "cook": every request it makes carries the recipe
    // and this id, so its tile counts adds of it, not ingredients (cooks()).
    var cook = extra.recipe ? rid() : "";
    if (extra.recipe) { body.recipe = extra.recipe; body.cook = cook; }
    function part(e) {
      var p = { id: e.id, from: e.from, qty: e.qty, by: WHO };
      if (cook) { p.recipe = extra.recipe; p.cook = cook; }
      return p;
    }
    send("items/add", body, function (st) {
      entries.forEach(function (e) {
        if (byId(st, e.id)) return;
        var live = onList(st, e.name);
        if (live) { // already there: one more request (the server adds it up too)
          var ps = live.parts && live.parts.length ? live.parts.slice()
            : [{ id: live.id, from: live.from || "", qty: live.qty || "", by: live.by || "" }];
          if (ps.some(function (p) { return p.id === e.id; })) return;
          ps.push(part(e));
          live.parts = ps.slice(-12);
          var q = addUp(live.qty || "", e.qty);
          if (q != null) live.qty = q;
          live.settled = false;
          return;
        }
        var k = key(e.name);
        for (var i = 0; i < st.items.length; i++) {
          var it = st.items[i];
          if (it.done && key(it.name) === k) {
            it.done = false; it.qty = e.qty; it.parts = [part(e)]; it.settled = false; delete it.doneAt;
            return;
          }
        }
        st.items.push({ id: e.id, name: e.name, qty: e.qty, cat: e.cat, done: false, at: t, from: e.from, by: WHO, parts: [part(e)] });
      });
    }, function (j) { flash(j.merged); });
    flash(dup);
    return { fresh: fresh, dup: dup, asks: asks };
  }
  // Void one request on an item — "Kit-Kat asked for 2" when Rock had it. The
  // amount becomes the sum of what's left. Undo puts the same request back (the
  // server lets an add with a voided request's id back in).
  function voidPart(itemId, partId, quiet) {
    var it = byId(current(), itemId), p = it && (it.parts || []).filter(function (x) { return x.id === partId; })[0];
    if (!it || !p || (it.parts || []).length < 2) return;
    send("items/unpart", { id: itemId, part: partId }, function (st) {
      var x = byId(st, itemId);
      if (!x || !x.parts) return;
      var left = x.parts.filter(function (y) { return y.id !== partId; });
      if (!left.length || left.length === x.parts.length) return;
      var q = left[0].qty || "";
      for (var i = 1; i < left.length && q != null; i++) q = addUp(q, left[i].qty || "");
      x.parts = left;
      if (q != null) x.qty = q;
      x.settled = false;
      if (left[0].by) x.by = left[0].by;
    });
    if (quiet) return;
    say("Took off " + (p.by || "that") + (p.by ? "'s request" : " request") + (p.qty ? " (" + p.qty + ")" : ""), { undo: function () {
      var body = { items: [{ id: p.id, name: it.name, qty: p.qty || "", cat: it.cat, from: p.from || "" }], by: p.by || WHO };
      send("items/add", body, function (st) {
        var x = byId(st, itemId);
        if (!x || (x.parts || []).some(function (y) { return y.id === p.id; })) return;
        x.parts = (x.parts || []).concat([p]);
        var q = addUp(x.qty || "", p.qty || "");
        if (q != null) x.qty = q;
        x.settled = false;
      });
    } });
  }
  function toggle(id, done) {
    send("items/toggle", { id: id, done: done }, function (st) {
      var it = byId(st, id);
      if (it) { it.done = done; if (done) it.doneAt = now(); else delete it.doneAt; }
    });
  }
  function edit(id, changes) {
    var body = Object.assign({ id: id }, changes);
    send("items/edit", body, function (st) {
      var it = byId(st, id);
      if (!it) return;
      Object.assign(it, changes);
      if ("qty" in changes) it.settled = true; // an amount set by hand is the decision a flag asks for
    });
  }
  function restore(items) {
    send("items/restore", { items: items }, function (st) {
      items.forEach(function (it) { if (!byId(st, it.id)) st.items.push(Object.assign({}, it)); });
    });
  }
  function remove(ids, label) {
    var s = current(), gone = s.items.filter(function (it) { return ids.indexOf(it.id) >= 0; });
    if (!gone.length) return;
    send("items/remove", { ids: ids }, function (st) {
      st.items = st.items.filter(function (it) { return ids.indexOf(it.id) < 0; });
    });
    say(label || (gone.length === 1 ? "Removed " + gone[0].name : "Removed " + gone.length + " items"),
      { undo: function () { restore(gone); } });
  }
  function clear(which) {
    var s = current(), gone = s.items.filter(function (it) { return which === "all" || it.done; });
    if (!gone.length) return;
    send("items/clear", { which: which }, function (st) {
      st.items = st.items.filter(function (it) { return !(which === "all" || it.done); });
    });
    say(which === "all" ? "Cleared the list" : "Cleared " + gone.length + " from the trolley",
      { undo: function () { restore(gone); } });
  }
  function saveRecipe(rec, done) {
    send("recipes/save", rec, function (st) {
      st.recipes = st.recipes.filter(function (r) { return r.id !== rec.id; })
        .concat([Object.assign({ used: 0 }, rec)])
        .sort(function (a, b) { return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1; });
    }, done);
  }
  function deleteRecipe(rec) {
    send("recipes/delete", { id: rec.id }, function (st) {
      st.recipes = st.recipes.filter(function (r) { return r.id !== rec.id; });
    });
    say("Deleted " + rec.name, { undo: function () { saveRecipe(rec); } });
  }

  // The usuals (stored as "staples" — the server's name for them): one per
  // name — the server folds a save onto an existing one of the same name
  // (key()), keeping its picture and group unless the save names them; this
  // does the same, so the screen agrees before the answer comes back.
  function usualOf(s, name) {
    var k = key(name);
    for (var i = 0; i < s.staples.length; i++) if (key(s.staples[i].name) === k) return s.staples[i];
    return null;
  }
  function saveUsual(u) {
    send("staples/save", u, function (s) {
      var k = key(u.name), keep = null;
      s.staples = s.staples.filter(function (x) {
        if (x.id === u.id || key(x.name) === k) { keep = x; return false; }
        return true;
      }).concat([Object.assign({}, keep ? { icon: keep.icon || "", group: keep.group || "" } : {}, u, keep ? { id: keep.id } : {})]);
    });
  }
  function deleteUsual(u) {
    send("staples/delete", { id: u.id }, function (s) {
      s.staples = s.staples.filter(function (x) { return x.id !== u.id; });
    });
    say("Took " + u.name + " out of the pantry", { undo: function () { saveUsual(u); } });
  }
  function saveGroup(g) {
    send("groups/save", { id: g.id, name: g.name }, function (s) {
      var hit = s.groups.filter(function (x) { return x.id === g.id; })[0];
      if (hit) hit.name = g.name;
      else if (!s.groups.some(function (x) { return x.name.toLowerCase() === g.name.toLowerCase(); }))
        s.groups = s.groups.concat([{ id: g.id, name: g.name }]);
    });
  }
  function deleteGroup(g) {
    var members = current().staples.filter(function (x) { return x.group === g.id; });
    send("groups/delete", { id: g.id }, function (s) {
      s.groups = s.groups.filter(function (x) { return x.id !== g.id; });
      s.staples = s.staples.map(function (x) { return x.group === g.id ? Object.assign({}, x, { group: "" }) : x; });
    });
    say("Deleted the " + g.name + " group", { undo: function () {
      saveGroup(g);
      members.forEach(function (x) { saveUsual(Object.assign({}, x)); });
    } });
  }

  // ── icons ────────────────────────────────────────────────────────────────
  function svg(d, cls) {
    return '<svg class="' + (cls || "") + '" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" ' +
      'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + d + '</svg>';
  }
  var I = {
    plus: svg('<path d="M12 5v14M5 12h14"/>'),
    minus: svg('<path d="M5 12h14"/>'),
    dots: svg('<circle cx="5" cy="12" r="1.2"/><circle cx="12" cy="12" r="1.2"/><circle cx="19" cy="12" r="1.2"/>'),
    check: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>',
    x: svg('<path d="M6 6l12 12M18 6L6 18"/>'),
    chev: svg('<path d="M6 9l6 6 6-6"/>', "sh-chev"),
    cloud: svg('<path d="M7 18a4.5 4.5 0 0 1-.6-9 6 6 0 0 1 11.4 1.6A3.8 3.8 0 0 1 17.5 18z"/><path d="M4 4l16 16"/>'),
    search: svg('<circle cx="11" cy="11" r="6"/><path d="M20 20l-4.5-4.5"/>'),
    next: svg('<path d="M9 6l6 6-6 6"/>', "sh-next"),
    pencil: svg('<path d="M4 20h4L19 9l-4-4L4 16z"/><path d="M13.5 6.5l4 4"/>'),
    flag: svg('<path d="M5 21V4M5 4h11l-2 4 2 4H5"/>'),
    tick: svg('<path d="M5 12.5l4.5 4.5L19 7.5"/>'),  // a plain tick (I.check is the animated one in .sh-box)
    up: svg('<path d="M6 15l6-6 6 6"/>'),
    down: svg('<path d="M6 9l6 6 6-6"/>'),
    order: svg('<path d="M7 4v16M3.5 7.5L7 4l3.5 3.5M17 20V4M13.5 16.5L17 20l3.5-3.5"/>'),
    cart: svg('<path d="M3 4h2.5l2.2 10.5h10.6L20.5 7H7"/><circle cx="9.5" cy="19" r="1.4"/><circle cx="17" cy="19" r="1.4"/>'),
    grip: svg('<circle cx="9" cy="6" r="1.3"/><circle cx="15" cy="6" r="1.3"/><circle cx="9" cy="12" r="1.3"/><circle cx="15" cy="12" r="1.3"/><circle cx="9" cy="18" r="1.3"/><circle cx="15" cy="18" r="1.3"/>')
  };
  var EMOJI = ("🍝 🍛 🍜 🍲 🥘 🫕 🍳 🥗 🌮 🌯 🫔 🥙 🧆 🍕 🍔 🌭 🍟 🥪 🍗 🍖 🥩 🥓 🐟 🍤 🦐 🦀 🍣 🍱 🍙 🥟 🍢 🍚 🥞 🧇 " +
    "🥐 🥯 🍞 🥖 🧀 🥚 🍰 🧁 🍪 🥧 🍩 🍨 🥣 🍎 🍓 🍌 🥦 🥕 🌽 🌶️ 🥑 🍄 🥔 🍠 🎃 🌿 🥡 🍽️").split(" ");
  // Each meal's tile takes the colour of its food (a hue; cards.css mixes it
  // into the tile). The HUD ignores it and stays in the viewer's colours.
  var FOOD_HUE = { "🍝": 4, "🍛": 38, "🍜": 30, "🍲": 14, "🥘": 18, "🫕": 40, "🍳": 46, "🥗": 100, "🌮": 44, "🌯": 34, "🫔": 30,
    "🥙": 32, "🧆": 28, "🍕": 10, "🍔": 26, "🌭": 12, "🍟": 44, "🥪": 36, "🍗": 24, "🍖": 14, "🥩": 356, "🥓": 8, "🐟": 205,
    "🍤": 18, "🦐": 14, "🦀": 6, "🍣": 12, "🍱": 350, "🍙": 210, "🥟": 36, "🍢": 20, "🍚": 200, "🥞": 34, "🧇": 38, "🥐": 34,
    "🥯": 30, "🍞": 32, "🥖": 32, "🧀": 46, "🥚": 44, "🍰": 340, "🧁": 320, "🍪": 30, "🥧": 26, "🍩": 330, "🍨": 300, "🥣": 210,
    "🍎": 358, "🍓": 350, "🍌": 50, "🥦": 110, "🥕": 24, "🌽": 50, "🌶️": 4, "🥑": 85, "🍄": 18, "🥔": 34, "🍠": 20, "🎃": 26, "🌿": 120, "🥡": 8 };
  function foodHue(icon, name) {
    if (FOOD_HUE[icon] != null) return FOOD_HUE[icon];
    for (var h = 0, i = 0; i < name.length; i++) h = (h * 31 + name.charCodeAt(i)) % 360;
    return h;
  }
  // A group's picture, guessed from its name (a group is only ever a name).
  var GROUP_ICONS = [["🧊", "fridge fridges chilled cold dairy"], ["❄️", "freezer frozen"], ["🥫", "cupboard cupboards pantry tins dry"],
    ["🧽", "cleaning clean laundry"], ["🧻", "paper toilet"], ["🧴", "toiletries beauty health personal bathroom"],
    ["🧁", "baking bake"], ["🥤", "drinks drink"], ["🍫", "snacks snack treats"], ["🐾", "pets pet cat cats dog dogs"],
    ["🍼", "baby"], ["🥬", "fruit veg produce garden"], ["🥖", "bread bakery"], ["🥩", "meat butcher"], ["🍷", "wine alcohol"], ["💊", "medicine meds"]];
  function groupIcon(name) {
    var w = String(name || "").toLowerCase().split(/[^a-z]+/);
    for (var i = 0; i < w.length; i++) for (var j = 0; w[i] && j < GROUP_ICONS.length; j++)
      if ((" " + GROUP_ICONS[j][1] + " ").indexOf(" " + w[i] + " ") >= 0) return GROUP_ICONS[j][0];
    return "🏷️";
  }

  // ── the headings: a handwritten title and a drawing in the tab's colours ──
  // Line art, coloured entirely by cards.css (classes, never literal colours),
  // so it follows the viewer's colour picker. The steam rises, the bubbles pop
  // and the sparkles twinkle — CSS only, and still for reduced motion.
  var SPARKS = '<g class="sp"><path d="M24 30l2.6 6 6 2.6-6 2.6-2.6 6-2.6-6-6-2.6 6-2.6z"/><path d="M156 42l1.8 4.2 4.2 1.8-4.2 1.8-1.8 4.2-1.8-4.2-4.2-1.8 4.2-1.8z"/></g>';
  var POT = '<svg class="sh-ill" viewBox="0 0 170 132" aria-hidden="true">' +
    '<ellipse class="shade" cx="86" cy="123" rx="52" ry="4.5"/>' +
    '<g class="st"><path d="M66 44c-9-9 9-15 0-27"/><path d="M86 39c-9-10 9-17 0-31"/><path d="M106 44c-9-9 9-15 0-27"/></g>' +
    '<path class="wood" d="M110 70L141 19"/><ellipse class="wood f" cx="145" cy="12.5" rx="6.5" ry="10" transform="rotate(31 145 12.5)"/>' +
    '<path class="grain" d="M143.5 8.5l2 6.5"/>' +
    '<path class="s f" d="M28 64v24a26 26 0 0 0 26 26h64a26 26 0 0 0 26-26V64"/>' +
    '<path class="band" d="M29 84q57 9 114 0M29 95q57 9 114 0"/>' +
    '<g class="dots"><circle cx="42" cy="91.4" r="1.9"/><circle cx="56" cy="93" r="1.9"/><circle cx="70" cy="93.8" r="1.9"/>' +
      '<circle cx="102" cy="93.8" r="1.9"/><circle cx="116" cy="93" r="1.9"/><circle cx="130" cy="91.4" r="1.9"/></g>' +
    '<path class="heart" d="M86 92.2c-1.6-2.6-6-2-5.4 1.4.5 2.6 5.4 5.2 5.4 5.2s4.9-2.6 5.4-5.2c.6-3.4-3.8-4-5.4-1.4z"/>' +
    '<path class="s" d="M28 70h-8a7 7 0 0 0 0 14h8M144 70h8a7 7 0 0 1 0 14h-8"/>' +
    '<g class="rivet"><circle cx="32.5" cy="73" r="1.7"/><circle cx="32.5" cy="81" r="1.7"/><circle cx="139.5" cy="73" r="1.7"/><circle cx="139.5" cy="81" r="1.7"/></g>' +
    '<ellipse class="soup" cx="86" cy="64" rx="54" ry="6.4"/>' +
    '<circle class="carrot" cx="67" cy="64.5" r="3.6"/><circle class="carrot-in" cx="67" cy="64.5" r="1.3"/>' +
    '<ellipse class="herb" cx="96" cy="63" rx="4.6" ry="2" transform="rotate(-22 96 63)"/><ellipse class="herb" cx="122" cy="64.5" rx="3.6" ry="1.7" transform="rotate(18 122 64.5)"/>' +
    '<circle class="pea" cx="108" cy="65.2" r="2.2"/><circle class="pea" cx="80" cy="66.6" r="1.8"/><circle class="pea" cx="52" cy="63.4" r="1.6"/>' +
    '<g class="bub"><circle cx="74" cy="60.5" r="2"/><circle cx="102" cy="59.5" r="1.6"/><circle cx="114" cy="61" r="1.2"/></g>' +
    '<ellipse class="s rim" cx="86" cy="64" rx="58" ry="8"/>' +
    '<path class="hl" d="M40 79v10a16 16 0 0 0 10 14"/>' +
    '<g class="leaf"><path class="stem" d="M6 126c8-14 20-20 34-22"/><ellipse cx="16" cy="112" rx="8" ry="4" transform="rotate(-40 16 112)"/>' +
      '<ellipse cx="28" cy="106" rx="8" ry="4" transform="rotate(-18 28 106)"/><ellipse cx="22" cy="121" rx="7" ry="3.6" transform="rotate(12 22 121)"/>' +
      '<path class="vein" d="M11 116l10-8M23 109l10-5"/></g>' + SPARKS + '</svg>';
  var BASKET = '<svg class="sh-ill" viewBox="0 0 170 132" aria-hidden="true">' +
    '<ellipse class="shade" cx="85" cy="123" rx="58" ry="4.5"/>' +
    '<path class="s" d="M40 64c0-42 90-42 90 0"/><path class="wrap" d="M52 33l6 5M62 27l5 6M75 23l3 7M95 23l-3 7M108 27l-5 6M118 33l-6 5"/>' +
    '<rect class="wood f" x="44" y="22" width="13" height="48" rx="6.5" transform="rotate(-24 50 46)"/>' +
    '<path class="grain" d="M44 38l8 3M47 47l8 3M50 56l8 3" transform="rotate(-24 50 46)"/>' +
    '<g class="leaf"><ellipse cx="104" cy="44" rx="9" ry="17" transform="rotate(22 104 44)"/><ellipse cx="116" cy="47" rx="8" ry="15" transform="rotate(44 116 47)"/>' +
      '<path class="vein" d="M100 58l7-26M112 58l9-22"/></g>' +
    '<path class="s f" d="M74 64V46c0-6 5-9 5-14v-8h10v8c0 5 5 8 5 14v18z"/><rect class="s lid" x="78" y="17" width="12" height="7" rx="2"/>' +
    '<path class="label" d="M77 46h14v9H77z"/>' +
    '<path class="s f" d="M18 62h134l-14 52H32z"/><path class="s rim" d="M14 62h142"/>' +
    '<path class="weave" d="M24 80h122M28 96h114M56 62l4 52M85 62v52M114 62l-4 52"/>' + SPARKS + '</svg>';
  var TROLLEY = '<svg class="sh-ill" viewBox="0 0 170 132" aria-hidden="true">' +
    '<ellipse class="shade" cx="94" cy="124" rx="58" ry="4.5"/>' +
    '<g class="goods">' +
      '<rect class="wood f" x="58" y="10" width="13" height="44" rx="6.5" transform="rotate(-18 64 32)"/>' +
      '<path class="grain" d="M58 22l8 3M60 31l8 3M62 40l8 3" transform="rotate(-18 64 32)"/>' +
      '<g class="leaf"><ellipse cx="98" cy="30" rx="9" ry="16" transform="rotate(18 98 30)"/><ellipse cx="110" cy="33" rx="8" ry="14" transform="rotate(40 110 33)"/>' +
        '<path class="vein" d="M95 44l5-26M107 46l8-22"/></g>' +
      '<path class="s f" d="M124 42V26c0-6 5-9 5-14V6h10v6c0 5 5 8 5 14v16z"/><rect class="s lid" x="127" y="-1" width="12" height="7" rx="2"/>' +
      '<path class="label" d="M127 26h14v8h-14z"/>' +
    '</g>' +
    '<path class="grip" d="M5 18h9"/><path class="s" d="M8 18h18l16 66"/>' +
    '<path class="s f" d="M30 40h132l-14 44H42z"/><path class="weave" d="M64 40l3 44M96 40v44M128 40l-3 44M34 62h124"/>' +
    '<path class="s" d="M42 84l-4 14h112"/>' +
    '<circle class="s f" cx="52" cy="112" r="9"/><circle class="hub" cx="52" cy="112" r="2.6"/>' +
    '<circle class="s f" cx="136" cy="112" r="9"/><circle class="hub" cx="136" cy="112" r="2.6"/>' + SPARKS + '</svg>';
  var SWASH = '<svg class="sh-swash" viewBox="0 0 200 18" preserveAspectRatio="none" aria-hidden="true"><path d="M4 12C40 3 80 4 112 9s58 6 84-4"/></svg>';
  // The list's subtitle is the trolley bar itself (drawProg paints it).
  var HERO = { list: ["Shopping", '<div class="sh-prog" data-sh-prog></div>', TROLLEY],
    pantry: ["Pantry", "<p>What we keep in</p>", BASKET], recipes: ["Recipes", "<p>What are we cooking tonight?</p>", POT] };
  function hero(k) {
    var h = HERO[k];
    return '<header class="sh-hero ' + k + '"><div class="sh-hero-t"><h3 class="sh-script">' + h[0] + '</h3>' + SWASH +
      h[1] + '</div>' + h[2] + '</header>';
  }

  // ── drawing: a keyed list, so rows MOVE (and can be animated) ────────────
  // Dash.paint morphs by position, which is right for cards whose shape
  // doesn't change; a list whose rows jump sections needs to know which row
  // is which. Each node is { k, sig, html }: an unchanged sig isn't touched
  // (so an open editor's inputs keep their text and focus), a changed one is
  // morphed in place (so the tick's transition runs), and survivors slide to
  // their new places (FLIP).
  function build(html) { var t = document.createElement("template"); t.innerHTML = html; return t.content.firstElementChild; }
  function update(el, html) {
    var n = build(html), i, a;
    for (i = 0; i < n.attributes.length; i++) { a = n.attributes[i]; if (el.getAttribute(a.name) !== a.value) el.setAttribute(a.name, a.value); }
    for (i = el.attributes.length - 1; i >= 0; i--) { a = el.attributes[i].name; if (!n.hasAttribute(a)) el.removeAttribute(a); }
    D.paint(el, n.innerHTML);
  }
  function anim(el, frames, ms) {
    if (CALM) return;
    try { Element.prototype.animate.call(el, frames, { duration: ms, easing: "cubic-bezier(.2,.7,.2,1)" }); } catch (_) {}
  }
  function keyed(box, nodes, animate) {
    var have = {}, top = {}, k, el, i;
    animate = animate && !CALM && box.offsetParent !== null;
    for (i = 0; i < box.children.length; i++) {
      el = box.children[i]; k = el.getAttribute("data-k");
      if (k) { have[k] = el; if (animate) top[k] = el.getBoundingClientRect().top; }
    }
    var want = {};
    nodes.forEach(function (n) { want[n.k] = 1; });
    // Out first, so nothing that stays has to be moved past them (moving a
    // node blurs whatever input inside it has focus).
    Object.keys(have).forEach(function (k2) { if (!want[k2]) { have[k2].remove(); delete have[k2]; } });
    var prev = null, made = [];
    nodes.forEach(function (n) {
      var e = have[n.k];
      if (!e) { e = build(n.html); made.push(e); } else if (e._sig !== n.sig) update(e, n.html);
      e._sig = n.sig;
      var at = prev ? prev.nextSibling : box.firstChild;
      if (at !== e) box.insertBefore(e, at);
      prev = e;
    });
    if (!animate) return;
    nodes.forEach(function (n) {
      var e = have[n.k];
      if (!e || top[n.k] == null) return;
      var dy = top[n.k] - e.getBoundingClientRect().top;
      if (Math.abs(dy) > 1) anim(e, [{ transform: "translateY(" + dy + "px)" }, { transform: "none" }], 320);
    });
    made.forEach(function (e) { anim(e, [{ opacity: 0, transform: "translateY(-6px) scale(.98)" }, { opacity: 1, transform: "none" }], 260); });
  }
  function flash(ids) {
    (ids || []).forEach(function (id) {
      var row = document.querySelector('#sh-list .sh-row[data-id="' + id + '"]');
      if (!row) return;
      row.classList.remove("flash");
      void row.offsetWidth;
      row.classList.add("flash");
      setTimeout(function () { row.classList.remove("flash"); }, 1200);
    });
  }

  // ── the list card ────────────────────────────────────────────────────────
  var L = null;
  function listShell() {
    var host = D.$("sh-list");
    if (!host) return null;
    if (L && host.contains(L.root)) return L;
    host.innerHTML =
      '<div class="sh">' +
        // List · Pantry · Recipes — still ONE card (you run down it in the
        // shop); a swipe across it on a phone goes to the next tab.
        '<div class="sh-tabs" role="tablist" aria-label="Shopping">' + TABS.map(function (t) {
          return '<button type="button" class="sh-tab" role="tab" id="sh-tab-' + t[0] + '" data-sh-tab="' + t[0] + '" aria-controls="sh-pane-' + t[0] + '">' +
            '<span class="sh-tab-i" aria-hidden="true">' + t[1] + '</span><span class="sh-tab-t">' + t[2] + '</span><i data-sh-tab-n></i></button>';
        }).join("") + '</div>' +
        '<div class="sh-pane" id="sh-pane-list" role="tabpanel" aria-labelledby="sh-tab-list" data-pane="list">' + hero("list") +
        '<form class="sh-add" autocomplete="off" data-sh-add>' +
          '<input class="sh-in" type="text" maxlength="300" placeholder="Add to the list… (milk, eggs, 300mL cream)" ' +
            'aria-label="Add to the shopping list" enterkeyhint="done" autocapitalize="sentences">' +
          '<button class="sh-plus" type="submit" aria-label="Add">' + I.plus + '</button>' +
        '</form>' +
        // Typing ONE thing opens its details: how much (with units) and the
        // aisle, guessed from the name until you pick one. Built once and
        // never repainted, like a sheet, so the other phone can't reset it.
        '<div class="sh-addx" data-sh-addx hidden>' + amountHtml("", "How much") +
          '<div class="sh-addx-cat"><span class="sh-label">Aisle <i data-add-hint>guessed</i></span>' +
            '<div class="sh-opts scroll" data-add-cats role="group" aria-label="Aisle">' + AISLES.map(function (a) {
              return '<button type="button" class="sh-opt" data-add-cat="' + a[0] + '" aria-pressed="false"><span aria-hidden="true">' + a[1] + '</span>' + esc(a[2]) + '</button>';
            }).join("") + '</div></div>' +
        '</div>' +
        '<div class="sh-chips" data-sh-chips></div>' +
        '<div class="sh-list" role="list" data-sh-items></div>' +
        '<div class="sh-foot" data-sh-foot></div>' +
        '</div>' +
        '<div class="sh-pane sh-pantry" id="sh-usuals" role="tabpanel" aria-labelledby="sh-tab-pantry" data-pane="pantry"></div>' +
        '<div class="sh-pane sh-recipes" id="sh-recipes" role="tabpanel" aria-labelledby="sh-tab-recipes" data-pane="recipes"></div>' +
      '</div>';
    var root = host.firstElementChild;
    L = { root: root, form: root.querySelector("[data-sh-add]"), input: root.querySelector(".sh-add .sh-in"),
      chips: root.querySelector("[data-sh-chips]"), list: root.querySelector("[data-sh-items]"),
      foot: root.querySelector("[data-sh-foot]"), prog: root.querySelector("[data-sh-prog]"),
      tabs: root.querySelectorAll("[data-sh-tab]"), panes: root.querySelectorAll("[data-pane]"),
      addx: root.querySelector("[data-sh-addx]"), first: true };
    L.amt = L.addx.querySelector("[data-amt]");
    swipe(root);
    L.input.addEventListener("input", function () { ui.typed = L.input.value; addSync(); refresh(); });
    L.form.addEventListener("submit", function (e) {
      e.preventDefault();
      var got = parseMany(L.input.value);
      if (!got.length) return;
      if (!L.addx.hidden && got.length === 1) { // one thing, with its details
        got[0].qty = amtRead(L.amt);
        got[0].cat = ui.addCat || got[0].cat;
      }
      var r = addItems(got);
      if (r.asks.length === 1 && got.length === 1) {
        var a = r.asks[0];
        say(a.name + " was already on the list — your request is on it too ⚑", { undo: function () { voidPart(a.item, a.part, true); } });
      } else if (r.asks.length) say(plural(r.asks.length, "thing was", "things were") + " already on the list — asked for again ⚑");
      L.input.value = ""; ui.typed = "";
      addSync();
      refresh();
      L.input.focus();
    });
    return L;
  }

  // The add box's details follow what's typed: shown for ONE thing (not a
  // comma list), the amount mirroring a typed one ("300ml cream") until you
  // touch the control, the aisle guessed until you pick one.
  function addSync() {
    if (!L) return;
    var raw = L.input.value, one = !!raw.trim() && !/[,;]/.test(raw);
    if (!one) { ui.addTouched = false; ui.addCat = ""; if (!L.addx.hidden) { L.addx.hidden = true; amtShow(L.amt, ""); } return; }
    var p = parse(raw) || { name: raw.trim(), qty: "" };
    if (L.addx.hidden) { L.addx.hidden = false; anim(L.addx, [{ opacity: 0, transform: "translateY(-6px)" }, { opacity: 1, transform: "none" }], 220); }
    if (!ui.addTouched) amtShow(L.amt, p.qty || "");
    var cat = ui.addCat || categorise(p.name);
    L.addx.querySelectorAll("[data-add-cat]").forEach(function (b) {
      var on = b.getAttribute("data-add-cat") === cat;
      if (b.classList.contains("on") !== on) {
        b.classList.toggle("on", on); b.setAttribute("aria-pressed", String(on));
        if (on) { // centre the guess in its row (not at the faded edge)
          var row = b.parentNode, d = b.getBoundingClientRect().left - row.getBoundingClientRect().left;
          row.scrollTo({ left: row.scrollLeft + d - (row.clientWidth - b.offsetWidth) / 2, behavior: CALM ? "auto" : "smooth" });
        }
      }
    });
    L.addx.querySelector("[data-add-hint]").textContent = ui.addCat ? "" : "guessed";
  }

  var icons = {}; // recipe name → its picture, for the "from" tag on a row
  // Doubled up: asked for by two or more adds (two recipes, or both of you)
  // and nobody has decided yet what's really needed (see the server's op_add).
  function isFlagged(it) { return !it.done && !it.settled && (it.parts || []).length >= 2; }
  function times(n) { return n === 2 ? "twice" : n + " times"; }
  function onceOr(n) { return n === 1 ? "once" : times(n); }
  function flagLabel(it) {
    var ps = it.parts || [], recipes = ps.filter(function (p) { return p.from; }).length;
    return recipes === ps.length ? plural(ps.length, "recipe", "recipes") + " — check" : "Added " + times(ps.length) + " — check";
  }
  // Only the circle ticks a row (rock, 2026-12-11: a tap on the name kept
  // ticking things by accident). The name is a button only when the thing was
  // asked for more than once: it drops down who asked, how much and for which
  // recipe, with Just one / Get both while that's undecided. Asked for once,
  // a tap on the name does nothing at all.
  function multiAsk(it) { return (it.parts || []).length >= 2; }
  function rowNode(it) {
    var meta = "", flagged = isFlagged(it), multi = multiAsk(it), open = multi && ui.open === it.id;
    // The chip says why the name opens, and its arrow shows that it does.
    if (flagged) meta += '<span class="sh-flag">' + I.flag + '<span>' + esc(flagLabel(it)) + '</span>' + I.chev + '</span>';
    else if (multi) meta += '<span class="sh-asks">' + plural(it.parts.length, "request", "requests") + I.chev + '</span>';
    if (it.from) meta += '<span class="sh-from">' + esc((icons[it.from.split(",")[0].trim()] || "🍳") + " " + it.from) + '</span>';
    if (it.by && it.by !== WHO) meta += '<span class="sh-by" title="' + esc("Added by " + it.by) + '">' + esc(it.by) + '</span>';
    // The quantity is its own control, outside the tick: tap it and it opens
    // into − 2L + for a few seconds (ui.step). A ticked row's is just a label.
    var qty = "";
    if (it.qty && it.done) {
      qty = '<span class="sh-qty">' + esc(it.qty) + '</span>';
    } else if (it.qty && ui.step === it.id) {
      var down = stepQty(it.qty, -1), up = stepQty(it.qty, 1);
      qty = '<span class="sh-stepper" role="group" aria-label="' + esc("How many " + it.name) + '">' +
        '<button type="button" class="sh-st" data-sh-step="-1" aria-label="Fewer"' + (down == null ? " disabled" : "") + '>' + I.minus + '</button>' +
        '<b aria-live="polite">' + esc(it.qty) + '</b>' +
        '<button type="button" class="sh-st" data-sh-step="1" aria-label="More"' + (up == null ? " disabled" : "") + '>' + I.plus + '</button></span>';
    } else if (it.qty) {
      qty = '<button type="button" class="sh-qty" data-sh-step-open aria-label="' + esc(it.qty + " — tap to change how many") + '">' + esc(it.qty) + '</button>';
    }
    var txt = '<span class="sh-txt"><span class="sh-name">' + esc(it.name) + '</span>' +
      (meta ? '<span class="sh-meta">' + meta + '</span>' : '') + '</span>';
    var html =
      '<div class="sh-row' + (it.done ? " done" : "") + (flagged ? " flagged" : "") + (open ? " open" : "") + '" role="listitem" data-k="i:' + it.id + '" data-id="' + it.id + '">' +
        '<button type="button" class="sh-tick" data-sh-tick aria-pressed="' + !!it.done + '" ' +
          'aria-label="' + esc((it.done ? "Put back: " : "Got it: ") + it.name) + '">' +
          '<span class="sh-box" aria-hidden="true">' + I.check + '</span></button>' +
        (multi
          ? '<button type="button" class="sh-main" data-sh-open aria-expanded="' + open + '" aria-label="' +
              esc(it.name + ": asked for " + times(it.parts.length) + ", tap to see who asked") + '">' + txt + '</button>'
          : '<div class="sh-main">' + txt + '</div>') +
        qty +
        '<button type="button" class="sh-more" data-sh-edit aria-label="' + esc("Change " + it.name) + '">' + I.dots + '</button>' +
        (open ? dropHtml(it, flagged) : '') +
      '</div>';
    return { k: "i:" + it.id, sig: html, html: html };
  }
  // ⇅ on an aisle with two or more: put them in the order you pick them up.
  function headNode(cat, n) {
    var a = AISLE[cat];
    var html = '<div class="sh-sec" data-k="h:' + cat + '"><span class="sh-sec-i" aria-hidden="true">' + a.icon + '</span>' +
      esc(a.label) + '<b>' + n + '</b>' +
      (n > 1 ? '<button type="button" class="sh-sec-mv" data-sh-sort="' + cat + '" aria-label="' + esc("Put " + a.label + " in your order") + '">' + I.order + '</button>' : '') +
      '</div>';
    return { k: "h:" + cat, sig: html, html: html };
  }
  // Within an aisle (Kit-Kat, 2026-12-16): where she put a thing, by its name,
  // so it goes back there the next time it's on the list. Unplaced ones after.
  function bySpot(s, a, b) {
    var x = s.spots[key(a)], y = s.spots[key(b)];
    if (x == null && y == null) return 0;
    if (x == null) return 1;
    if (y == null) return -1;
    return x - y;
  }

  function drawList(s) {
    var C = listShell();
    if (!C) return;
    icons = {};
    s.recipes.forEach(function (r) { icons[r.name] = r.icon || "🍽️"; });
    var todo = s.items.filter(function (i) { return !i.done; });
    var got = s.items.filter(function (i) { return i.done; });
    var nodes = [], groups = {};
    if (!s.items.length) {
      nodes.push({ k: "empty", sig: "1", html: '<div class="sh-empty" data-k="empty"><span aria-hidden="true">🧺</span>' +
        '<b>Nothing on the list</b>Add something above, tap a usual, or pick a recipe.</div>' });
    } else if (!todo.length) {
      nodes.push({ k: "alldone", sig: "1", html: '<div class="sh-empty done" data-k="alldone"><span aria-hidden="true">🎉</span>' +
        '<b>Got everything</b>Clear the trolley when you\'re home.</div>' });
    }
    todo.forEach(function (it) { (groups[aisleOf(it.cat)] = groups[aisleOf(it.cat)] || []).push(it); });
    aisleList(s).forEach(function (a) {
      var g = groups[a[0]];
      if (!g) return;
      g.sort(function (x, y) { return bySpot(s, x.name, y.name) || (x.at - y.at) || (x.id < y.id ? -1 : 1); });
      nodes.push(headNode(a[0], g.length));
      g.forEach(function (it) { nodes.push(rowNode(it)); });
    });
    if (got.length) {
      var gh = '<div class="sh-sec sh-got' + (ui.got ? " open" : "") + '" data-k="h:got">' +
        '<button type="button" class="sh-got-t" data-sh-got aria-expanded="' + ui.got + '">' +
          '<span class="sh-sec-i" aria-hidden="true">✓</span>In the trolley<b>' + got.length + '</b>' + I.chev + '</button>' +
        '<button type="button" class="sh-btn ghost sm" data-sh-clear>Clear</button></div>';
      nodes.push({ k: "h:got", sig: gh, html: gh });
      if (ui.got) {
        got.sort(function (x, y) { return (y.doneAt || 0) - (x.doneAt || 0) || (x.id < y.id ? -1 : 1); });
        got.forEach(function (it) { nodes.push(rowNode(it)); });
      }
    }
    keyed(C.list, nodes, !C.first);
    C.first = false;

    D.paint(C.chips, chipsHtml(s));

    var waiting = queue.length, flagged = todo.filter(isFlagged).length;
    var armed = Date.now() - ui.clearArm < 3000;
    D.paint(C.foot,
      (offline && waiting
        ? '<span class="sh-sync">' + I.cloud + 'Offline — ' + waiting + ' change' + (waiting === 1 ? "" : "s") + ' waiting, sent when you\'re back</span>'
        : '<span class="sh-count">' + (todo.length ? '<b>' + todo.length + '</b> to get' : 'Nothing to get') +
            (got.length ? ' · <b>' + got.length + '</b> in the trolley' : '') +
            (flagged ? ' · <em>' + I.flag + flagged + ' to check</em>' : '') + '</span>') +
      (s.items.length ? '<span class="sh-foot-btns"><button type="button" class="sh-btn ghost sm" data-sh-aisles>' + I.order + esc(shopName(s) || "Aisle order") + '</button>' +
        '<button type="button" class="sh-btn ghost sm bad' + (armed ? " armed" : "") + '" data-sh-clearall>' +
        (armed ? "Tap again to clear" : "Clear list") + '</button></span>' : ''));
  }

  // While typing in the add box: pantry things that match (with their usual
  // amounts), then anything bought before. Nothing when the box is empty —
  // the pantry has its own tab.
  function chipsHtml(s) {
    var typed = key(ui.typed.split(/[,;]/).pop().replace(/^\s*\d+\S*\s*/, ""));
    if (!typed) return "";
    var on = {}, seen = {}, list = [];
    s.items.forEach(function (i) { if (!i.done) on[key(i.name)] = 1; });
    function hit(name) { var k = key(name); return k.indexOf(typed) >= 0 && k !== typed && !on[k] && !seen[k]; }
    s.staples.filter(function (x) { return hit(x.name); }).forEach(function (x) {
      seen[key(x.name)] = 1; list.push({ name: x.name, qty: x.qty || "", icon: iconFor(x) });
    });
    Object.keys(hist).map(function (k) { return hist[k]; }).filter(function (h) { return hit(h.name); })
      .sort(function (a, b) { return (key(b.name).indexOf(typed) === 0) - (key(a.name).indexOf(typed) === 0) || b.n - a.n; })
      .forEach(function (h) { seen[key(h.name)] = 1; list.push({ name: h.name, qty: "" }); });
    list = list.slice(0, 6);
    if (!list.length) return "";
    return '<span class="sh-chips-h">Suggestions</span>' + list.map(function (h) {
      return '<button type="button" class="sh-chip" data-sh-quick="' + esc(h.name) + '" data-qty="' + esc(h.qty) + '">' +
        (h.icon ? '<span aria-hidden="true">' + pic(h.icon) + '</span>' : I.plus) + esc(h.name) + (h.qty ? '<small>' + esc(h.qty) + '</small>' : '') + '</button>';
    }).join("");
  }

  // ── a picture for a thing, from its name ─────────────────────────────────
  // Used by the usuals and recipe ingredients (each its own picture, not its
  // aisle's); a picture someone picks is stored on the usual and wins. Same lookup as
  // categorise(): a phrase first, then the LAST word that means something
  // ("bin bags" → bin → 🗑️, "chicken stock" → stock → 🥫). Unknown → the aisle's.
  var ICON_WORDS = {
    "🍎": "apple", "🍌": "banana", "🍊": "orange mandarin", "🍋": "lemon lime", "🍓": "strawberry berry raspberry",
    "🫐": "blueberry", "🍇": "grape", "🍉": "watermelon melon rockmelon", "🍍": "pineapple", "🥭": "mango",
    "🥝": "kiwi kiwifruit", "🍐": "pear", "🍑": "peach nectarine apricot plum", "🍒": "cherry", "🥑": "avocado",
    "🍅": "tomato", "🥔": "potato", "🧅": "onion shallot leek", "🧄": "garlic", "🥕": "carrot",
    "🥬": "lettuce cabbage kale spinach choy silverbeet rocket", "🫚": "ginger", "🥦": "broccoli broccolini cauliflower",
    "🥒": "cucumber zucchini", "🍆": "eggplant", "🍄": "mushroom", "🎃": "pumpkin", "🌽": "corn sweetcorn cob",
    "🌶️": "chilli chili", "🫑": "capsicum", "🌿": "herb coriander cilantro parsley basil mint dill rosemary thyme sage chive oregano lemongrass",
    "🥗": "salad", "🫘": "bean chickpea lentil",
    "🍞": "bread loaf sourdough", "🥖": "baguette", "🥐": "croissant", "🥯": "bagel", "🫓": "wrap tortilla pita naan",
    "🧁": "muffin cupcake", "🍰": "cake", "🍩": "donut doughnut",
    "🍗": "chicken drumstick wing thigh", "🥩": "beef steak lamb mince veal brisket", "🥓": "bacon ham prosciutto salami",
    "🍖": "pork rib roast", "🌭": "sausage snag", "🐟": "fish salmon barramundi snapper cod fillet tuna sardine",
    "🦐": "prawn shrimp",
    "🥛": "milk cream", "🧀": "cheese feta parmesan mozzarella cheddar haloumi halloumi brie camembert ricotta",
    "🧈": "butter margarine", "🥚": "egg", "🍦": "icecream gelato", "🥄": "yoghurt yogurt custard",
    "🍚": "rice", "🍝": "pasta spaghetti penne noodle lasagne fettuccine linguine macaroni", "🥣": "cereal oat muesli granola weetbix",
    "🥫": "tin can soup stock broth passata gravy", "🫒": "olive oil", "🧂": "salt pepper spice seasoning paprika cumin",
    "🍯": "honey syrup", "🫙": "jam vegemite nutella mayo mayonnaise mustard sauce paste pickle", "🌾": "flour cornflour cornstarch",
    "🍬": "sugar lolly lollie", "🍫": "chocolate choc", "🍪": "biscuit cookie", "🥜": "nut peanut almond cashew",
    "🍿": "popcorn", "🥨": "pretzel", "@chips": "chip crisp dorito twistie pringle cheezel smith kettle",
    "@crackers": "cracker shape jatz sao vitaweat cruskit",
    "☕️": "coffee", "🍵": "tea", "🧃": "juice", "@cordial": "cordial", "🥤": "soda coke cola softdrink lemonade kombucha",
    "🍺": "beer", "🍷": "wine", "💧": "water",
    "🗑️": "bin garbage rubbish", "🧽": "sponge dishwashing detergent scourer", "🧺": "laundry softener",
    "@tablets": "dishwasher", "@spray": "spray cleaner windex",
    "🧻": "toilet napkin", "@tissues": "tissue kleenex", "@towel": "towel", "🧼": "soap", "🧴": "shampoo conditioner lotion sunscreen moisturiser moisturizer bodywash",
    "🪥": "toothbrush toothpaste floss", "🧹": "broom", "🪣": "bucket bleach", "🔋": "battery",
    "💡": "bulb", "🕯️": "candle", "💊": "panadol paracetamol ibuprofen nurofen vitamin", "🩹": "plaster bandaid",
    "🍼": "nappy formula", "🐱": "cat kitty litter", "🐶": "dog", "🌯": "burrito", "@sauce": "ketchup sriracha"
  };
  // Checked in order, before single words: "cordial" anywhere wins over the
  // "tea" at the end of "Cordial - Peach Iced Tea".
  var ICON_PHRASES = [
    ["cordial", "@cordial"], ["iced tea", "@cordial"], ["ice tea", "@cordial"], ["grain wave", "@chips"], ["hot chip", "🍟"],
    ["toilet paper", "🧻"], ["toilet roll", "🧻"], ["toilet tissue", "🧻"], ["paper towel", "@towel"], ["kitchen towel", "@towel"],
    ["kitchen roll", "@towel"], ["bin bag", "🗑️"], ["bin liner", "🗑️"], ["garbage bag", "🗑️"],
    ["washing powder", "@powder"], ["laundry powder", "@powder"], ["dishwasher", "@tablets"], ["dishwashing", "🧽"],
    ["spray and wipe", "@spray"], ["glen 20", "@spray"], ["tomato sauce", "@sauce"], ["bbq sauce", "@sauce"],
    ["barbecue sauce", "@sauce"], ["sweet chilli", "@sauce"],
    ["chili powder", "🧂"], ["chilli powder", "🧂"], ["onion powder", "🧂"], ["garlic powder", "🧂"], ["curry powder", "🧂"], ["ginger powder", "🧂"], ["ginger beer", "🥤"],
    ["baking powder", "🧂"], ["cayenne", "🧂"], ["salt and pepper", "🧂"], ["bell pepper", "🫑"], ["vinegar", "🫙"],
    ["laundry", "🧺"], ["olive oil", "🫒"], ["ice cream", "🍦"],
    ["peanut butter", "🥜"], ["coconut milk", "🥥"], ["coconut cream", "🥥"], ["tea bag", "🍵"], ["cat food", "🐱"],
    ["dog food", "🐶"], ["hand wash", "🧼"], ["body wash", "🧴"], ["sweet potato", "🍠"], ["spring onion", "🧅"],
    ["baked bean", "🥫"], ["chopped tomato", "🥫"], ["tinned tomato", "🥫"], ["diced tomato", "🥫"], ["tomato paste", "🫙"],
    ["maple syrup", "🍯"], ["soy sauce", "🫙"], ["sour cream", "🥛"], ["cream cheese", "🧀"],
    ["fish finger", "🐟"], ["garlic bread", "🥖"]
  ];
  var ICON_KW = {};
  Object.keys(ICON_WORDS).forEach(function (e) { ICON_WORDS[e].split(" ").forEach(function (w) { if (w) ICON_KW[key(w)] = e; }); });
  function iconFor(x) {
    if (x.icon) return x.icon;
    var k = key(x.name), padded = " " + k + " ";
    for (var i = 0; i < ICON_PHRASES.length; i++) if (padded.indexOf(" " + ICON_PHRASES[i][0]) >= 0) return ICON_PHRASES[i][1];
    var words = k.split(/[^a-z]+/).filter(Boolean);
    for (var j = words.length - 1; j >= 0; j--) { var e = ICON_KW[key(words[j])]; if (e) return e; }
    return AISLE[aisleOf(x.cat || categorise(x.name))].icon;
  }
  // What can be picked for a staple: roughly by aisle, so it's quick to scan.
  var STAPLE_ICONS = ("🍎 🍌 🍊 🍋 🍓 🫐 🍇 🍉 🍍 🥭 🥝 🍐 🍑 🍒 🥑 🍅 🥔 🍠 🧅 🧄 🥕 🥬 🥦 🥒 🍆 🍄 🎃 🌽 🌶️ 🫑 " +
    "🌿 🌱 🍃 🥗 🍞 🥖 🥐 🥯 🫓 🧁 🍗 🥩 🥓 🍖 🌭 🐟 🦐 🥛 🧀 🧈 🥚 🍦 🥄 " +
    "🍚 🍝 🥣 🥫 🫘 🫒 🧂 🍯 🫙 @sauce 🌾 🍬 🍫 🍪 @crackers @chips 🥜 🍿 🍟 ☕️ 🍵 🧃 @cordial 🥤 🍺 🍷 💧 " +
    "🗑️ 🧽 @tablets 🧺 @powder 🧻 @towel @tissues 🧼 🧴 @spray 🪥 🧹 🪣 🔋 💡 🕯️ 💊 🩹 🍼 🐱 🐶 🐾 🎁 🛒").split(" ");

  // ── pictures emoji doesn't have, drawn here ─────────────────────────────
  // A packet of chips, a box of crackers, a cordial bottle, a tissue box, a
  // kitchen roll, washing powder, dishwasher tablets, a spray cleaner, a
  // sauce bottle. Stored on a pantry thing as "@name" (like an emoji, it
  // fits the server's icon field) and drawn by pic(), which every place that
  // shows a picture goes through. Fixed colours, like emoji themselves.
  var ART = {
    "@chips": '<polygon points="15,11 15,9 17.8,4.6 20.7,9 23.5,4.6 26.3,9 29.2,4.6 32,9 34.8,4.6 37.7,9 40.5,4.6 43.3,9 46.2,4.6 49,9 49,11" fill="#e5533d" stroke="#9c2f1f" stroke-width="2" stroke-linejoin="round"/>' +
      '<polygon points="15,53 15,55 17.8,59.4 20.7,55 23.5,59.4 26.3,55 29.2,59.4 32,55 34.8,59.4 37.7,55 40.5,59.4 43.3,55 46.2,59.4 49,55 49,53" fill="#e5533d" stroke="#9c2f1f" stroke-width="2" stroke-linejoin="round"/>' +
      '<path d="M15 9h34l2 6c3 12 3 22 0 34l-2 6H15l-2-6c-3-12-3-22 0-34z" fill="#e5533d" stroke="#9c2f1f" stroke-width="2" stroke-linejoin="round"/>' +
      '<path d="M13 21c12-4 26-4 38 0v7c-12-4-26-4-38 0z" fill="#f7c948"/>' +
      '<path d="M21 40c2-6 8-9 12-8 5 1 9 5 9 9-1 5-6 8-11 8-6 0-11-3-10-9z" fill="#f6d77a" stroke="#c18f2b" stroke-width="1.8"/>' +
      '<g fill="#c18f2b"><circle cx="28" cy="39" r="1.1"/><circle cx="34" cy="43.5" r="1.1"/><circle cx="36.5" cy="37" r="1"/></g>' +
      '<path d="M18 14c-1.5 9-1.5 25 0 36" fill="none" stroke="#fff" stroke-opacity=".35" stroke-width="2.4" stroke-linecap="round"/>',
    "@crackers": '<path d="M14 12l6-6h36l-6 6z" fill="#f6bd61" stroke="#a5651a" stroke-width="2" stroke-linejoin="round"/>' +
      '<path d="M50 12l6-6v44l-6 6z" fill="#d98a26" stroke="#a5651a" stroke-width="2" stroke-linejoin="round"/>' +
      '<path d="M14 12h36v44H17a3 3 0 0 1-3-3z" fill="#f0a23b" stroke="#a5651a" stroke-width="2" stroke-linejoin="round"/>' +
      '<rect x="18" y="17" width="28" height="9" rx="2" fill="#8a3d12"/><path d="M22 21.5h20" stroke="#f6bd61" stroke-width="2" stroke-dasharray="3 2"/>' +
      '<path d="M22 37l5-3 5 3v6l-5 3-5-3z" fill="#f7d48a" stroke="#b07a2a" stroke-width="1.5" stroke-linejoin="round"/>' +
      '<circle cx="38" cy="46" r="5" fill="#f7d48a" stroke="#b07a2a" stroke-width="1.5"/><path d="M34 31h8l-4 6z" fill="#f7d48a" stroke="#b07a2a" stroke-width="1.5" stroke-linejoin="round"/>' +
      '<g fill="#b07a2a"><circle cx="27" cy="40" r=".9"/><circle cx="38" cy="46" r=".9"/><circle cx="36.5" cy="44" r=".7"/></g>',
    "@cordial": '<rect x="27" y="4" width="10" height="7" rx="1.6" fill="#e2564b" stroke="#9e3029" stroke-width="1.6"/>' +
      '<path d="M28 11h8v5c6 3 9 8 9 14v24a5 5 0 0 1-5 5H24a5 5 0 0 1-5-5V30c0-6 3-11 9-14z" fill="#eaf4f8" stroke="#7d98a6" stroke-width="2" stroke-linejoin="round"/>' +
      '<path d="M21 31h22v23a3 3 0 0 1-3 3H24a3 3 0 0 1-3-3z" fill="#f39a5c"/><path d="M21 31c4 2 8 2 11 0s7-2 11 0" fill="none" stroke="#f8c08f" stroke-width="1.6"/>' +
      '<rect x="22.5" y="37" width="19" height="12" rx="2.5" fill="#fff8ec" stroke="#d9a777" stroke-width="1.2"/>' +
      '<circle cx="32" cy="43.4" r="3.6" fill="#f07c3e"/><path d="M32 39.8c1.5-1.8 3.4-2 4.6-1.6-1 1.4-2.6 2.2-4.6 1.6z" fill="#5fae5a"/>' +
      '<path d="M24.5 21c-1.8 2-2.6 4.5-2.6 7" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-opacity=".85"/>',
    "@tissues": '<rect x="8" y="25" width="48" height="31" rx="4" fill="#7cc1e4" stroke="#3a7fa6" stroke-width="2"/>' +
      '<g fill="#bfe3f4"><circle cx="16" cy="45" r="3"/><circle cx="48" cy="41" r="2.6"/><circle cx="30" cy="50" r="2.2"/><circle cx="41" cy="51" r="1.6"/></g>' +
      '<g fill="#fff"><circle cx="16" cy="45" r="1.1"/><circle cx="48" cy="41" r="1"/></g>' +
      '<ellipse cx="32" cy="29" rx="11.5" ry="3.2" fill="#2d6a8c"/>' +
      '<path d="M23.5 29.5C21 21 26.5 12.5 33 8c.2 5.5 5.2 8.5 7 12.5 1.6 3.6.6 7-.5 9z" fill="#fff" stroke="#b9c7cf" stroke-width="1.8" stroke-linejoin="round"/>' +
      '<path d="M31 14c-2 4-3 9-2 14" fill="none" stroke="#dbe4e9" stroke-width="1.4" stroke-linecap="round"/>',
    "@towel": '<ellipse cx="32" cy="57.5" rx="19" ry="4" fill="#b07a46" stroke="#7a5230" stroke-width="1.6"/>' +
      '<rect x="30.5" y="3" width="3" height="10" rx="1.5" fill="#b07a46"/>' +
      '<path d="M17 13h30v38a4 4 0 0 1-4 4H21a4 4 0 0 1-4-4z" fill="#fbfaf5" stroke="#aab6bd" stroke-width="2"/>' +
      '<path d="M41 16v36" stroke="#e1e7ea" stroke-width="5" stroke-linecap="round"/>' +
      '<path d="M17 27h30M17 41h30" stroke="#b7c3ca" stroke-width="1.4" stroke-dasharray="2 2"/>' +
      '<g fill="#6aa9dc"><path d="M24 18.5l2 2-2 2-2-2z"/><path d="M35 20l1.6 1.6-1.6 1.6-1.6-1.6z"/><path d="M29 32.5l2 2-2 2-2-2z"/>' +
        '<path d="M38 34l1.6 1.6-1.6 1.6-1.6-1.6z"/><path d="M24 46l2 2-2 2-2-2z"/><path d="M35 47l1.6 1.6-1.6 1.6-1.6-1.6z"/></g>' +
      '<ellipse cx="32" cy="13" rx="15" ry="4" fill="#fff" stroke="#aab6bd" stroke-width="2"/><ellipse cx="32" cy="13" rx="4.5" ry="1.6" fill="#c89a63"/>',
    "@powder": '<rect x="10" y="15" width="42" height="43" rx="4" fill="#3f84dc" stroke="#22508e" stroke-width="2"/>' +
      '<path d="M10 23h42" stroke="#22508e" stroke-width="1.6"/><rect x="24" y="17.3" width="14" height="3.4" rx="1.7" fill="#1f4a83"/>' +
      '<g fill="#cfe6ff"><circle cx="19" cy="31" r="3"/><circle cx="26" cy="28.5" r="2"/><circle cx="44" cy="30.5" r="2.4"/></g>' +
      '<path d="M14 40c6-7 12-7 18 0s12 7 18 0" fill="none" stroke="#fff" stroke-width="3" stroke-linecap="round"/>' +
      '<path d="M38 47h19l-2.6 11H40.6z" fill="#f2c94c" stroke="#b08a1e" stroke-width="1.6" stroke-linejoin="round"/>' +
      '<path d="M38.5 47c2-4.2 6.2-5.6 9-5.6s7 1.4 9 5.6z" fill="#fff" stroke="#cdd8e4" stroke-width="1.2"/>',
    "@tablets": '<g transform="rotate(-12 23 31)"><rect x="8" y="20" width="30" height="22" rx="5" fill="#fff"/>' +
        '<path d="M8 31h30v6a5 5 0 0 1-5 5H13a5 5 0 0 1-5-5z" fill="#4f8fe0"/><circle cx="23" cy="31" r="4.4" fill="#e5484d" stroke="#a52a2e" stroke-width="1.2"/>' +
        '<rect x="8" y="20" width="30" height="22" rx="5" fill="none" stroke="#8ea4b6" stroke-width="1.8"/></g>' +
      '<g transform="rotate(8 40 42)"><rect x="24" y="30" width="32" height="24" rx="5" fill="#fff"/>' +
        '<path d="M24 42h32v7a5 5 0 0 1-5 5H29a5 5 0 0 1-5-5z" fill="#4f8fe0"/><circle cx="40" cy="42" r="5" fill="#e5484d" stroke="#a52a2e" stroke-width="1.2"/>' +
        '<path d="M37.8 40.4a2.4 2.4 0 0 1 2.8-1.2" fill="none" stroke="#fff" stroke-width="1.2" stroke-linecap="round"/>' +
        '<rect x="24" y="30" width="32" height="24" rx="5" fill="none" stroke="#8ea4b6" stroke-width="1.8"/></g>' +
      '<g fill="none" stroke="#7fc3f0" stroke-width="1.6"><circle cx="51" cy="15" r="4"/><circle cx="58" cy="24" r="2.4"/><circle cx="11" cy="53" r="2.8"/></g>',
    "@spray": '<path d="M24 27h16l3 6v21a5 5 0 0 1-5 5H26a5 5 0 0 1-5-5V33z" fill="#58c4a5" stroke="#2c7d66" stroke-width="2" stroke-linejoin="round"/>' +
      '<rect x="25" y="21" width="14" height="7" rx="1.5" fill="#f2f2f2" stroke="#8c99a3" stroke-width="1.6"/>' +
      '<path d="M22 8h21l6 4v5H31l-2 4h-7z" fill="#f2f2f2" stroke="#8c99a3" stroke-width="1.6" stroke-linejoin="round"/>' +
      '<path d="M29 21l-3 8 4 1 2.4-9" fill="#f2f2f2" stroke="#8c99a3" stroke-width="1.4" stroke-linejoin="round"/>' +
      '<path d="M49 12.5h3" stroke="#8c99a3" stroke-width="2" stroke-linecap="round"/>' +
      '<g fill="#9fdcf7"><circle cx="56" cy="9" r="1.6"/><circle cx="58.5" cy="14" r="1.3"/><circle cx="56" cy="19" r="1.1"/></g>' +
      '<rect x="25" y="38" width="14" height="12" rx="2" fill="#fff" fill-opacity=".85"/><path d="M28 44h8" stroke="#2c7d66" stroke-width="1.6" stroke-linecap="round"/>',
    "@sauce": '<path d="M29 4h6l1 7h-8z" fill="#f3f3f3" stroke="#9aa5ad" stroke-width="1.5" stroke-linejoin="round"/>' +
      '<rect x="25" y="11" width="14" height="7" rx="2" fill="#f3f3f3" stroke="#9aa5ad" stroke-width="1.6"/>' +
      '<path d="M26 18h12c5 4 8 10 8 18v17a6 6 0 0 1-6 6H24a6 6 0 0 1-6-6V36c0-8 3-14 8-18z" fill="#d93a2b" stroke="#8f2117" stroke-width="2"/>' +
      '<rect x="21" y="34" width="22" height="13" rx="3" fill="#fff6e6" stroke="#c9a27a" stroke-width="1.2"/>' +
      '<circle cx="32" cy="41" r="3.8" fill="#e8453a"/><path d="M30 37.8c1-1 3-1 4 0" fill="none" stroke="#5aa253" stroke-width="1.6" stroke-linecap="round"/>' +
      '<path d="M23 24c-2 3-3 6-3 10" fill="none" stroke="#fff" stroke-opacity=".5" stroke-width="2.2" stroke-linecap="round"/>'
  };
  // A picture as HTML: one of ours, drawn, or an emoji (escaped — a stored
  // picture comes back from the server and is never trusted as markup).
  function pic(icon) {
    return ART[icon] ? '<svg class="sh-art" viewBox="0 0 64 64" aria-hidden="true">' + ART[icon] + '</svg>' : esc(icon || "");
  }

  // ── small shared bits ────────────────────────────────────────────────────
  function plural(n, one, many) { return n + " " + (n === 1 ? one : many); }
  function recipe(s, id) { for (var i = 0; i < s.recipes.length; i++) if (s.recipes[i].id === id) return s.recipes[i]; return null; }
  // How many times a recipe is on the list: its adds ("cooks") that still
  // have something there, ticked or not, until the list is cleared. Requests
  // from before cooks were tagged know only the recipe's name, one per add
  // on each thing, so the most on any one thing stands in for them.
  function cooks(s, r) {
    var seen = {}, n = 0, old = 0;
    s.items.forEach(function (it) {
      var o = 0;
      (it.parts || []).forEach(function (p) {
        if (p.cook) { if (p.recipe === r.id && !seen[p.cook]) { seen[p.cook] = 1; n++; } }
        else if (p.from && p.from === r.name) o++;
      });
      if (o > old) old = o;
    });
    return n + old;
  }
  function usual(s, id) { for (var i = 0; i < s.staples.length; i++) if (s.staples[i].id === id) return s.staples[i]; return null; }
  function group(s, id) { for (var i = 0; i < s.groups.length; i++) if (s.groups[i].id === id) return s.groups[i]; return null; }
  function clean(v) { return String(v || "").replace(/\s+/g, " ").trim(); }
  // a recipe's note keeps its lines (the server's clean_note)
  function cleanNote(v) {
    return String(v || "").split(/\r?\n|\r/).map(clean).join("\n").replace(/\n{3,}/g, "\n\n").trim().slice(0, 600);
  }
  // A labelled block in a sheet.
  function field(label, html, hint) {
    return '<div class="sh-field"><span class="sh-label">' + esc(label) + (hint ? '<small>' + esc(hint) + '</small>' : '') + '</span>' + html + '</div>';
  }
  function aisleChips(sel) {
    return aisleList(current()).map(function (a) {
      return '<button type="button" class="sh-opt' + (sel === a[0] ? " on" : "") + '" data-pick-cat="' + a[0] + '" aria-pressed="' + (sel === a[0]) + '">' +
        '<span aria-hidden="true">' + a[1] + '</span>' + esc(a[2]) + '</button>';
    }).join("");
  }

  // ── ONE amount control, used by every editor: − amount + and the units ───
  // Steps by unit (stepQty); a unit typed into the box ("300ml") wins over the
  // chips; tapping a unit on an empty box starts it somewhere sensible.
  function unitChips(sel) {
    var list = UNITS.slice();
    if (sel && !list.some(function (u) { return u[0] === sel; })) list.push([sel, sel]); // "cloves"
    return list.map(function (u) {
      return '<button type="button" class="sh-opt' + (u[0] === sel ? " on" : "") + '" data-amt-unit="' + esc(u[0]) + '" aria-pressed="' + (u[0] === sel) + '">' + esc(u[1]) + '</button>';
    }).join("");
  }
  function amountHtml(q, label) {
    var p = parseQty(q);
    return '<div class="sh-amt" data-amt>' +
      '<div class="sh-qrow">' +
        '<button type="button" class="sh-st" data-amt-step="-1" aria-label="Less">' + I.minus + '</button>' +
        '<input class="sh-in" data-amt-n inputmode="decimal" maxlength="16" placeholder="1" aria-label="' + esc(label || "Amount") + '" value="' +
          esc(p.n == null ? p.raw || "" : num(p.n)) + '">' +
        '<button type="button" class="sh-st" data-amt-step="1" aria-label="More">' + I.plus + '</button>' +
      '</div>' +
      '<div class="sh-opts" data-amt-units role="group" aria-label="Unit">' + unitChips(p.n == null ? "" : p.u) + '</div>' +
    '</div>';
  }
  function amtRead(box) {
    var amt = clean(box.querySelector("[data-amt-n]").value);
    var on = box.querySelector("[data-amt-unit].on"), u = on ? on.getAttribute("data-amt-unit") : "";
    if (!amt) return "";
    var p = parseQty(amt);
    if (p.n == null) return amt + (u ? " " + u : "");
    return p.u ? fmtQty(p.n, p.u) : fmtQty(p.n, u);
  }
  function amtShow(box, q) {
    var p = parseQty(q), u = p.n == null ? "" : p.u, units = box.querySelector("[data-amt-units]");
    box.querySelector("[data-amt-n]").value = p.n == null ? p.raw || "" : num(p.n);
    if (!units.querySelector('[data-amt-unit="' + u + '"]')) units.innerHTML = unitChips(u);
    units.querySelectorAll("[data-amt-unit]").forEach(function (b) {
      var on = b.getAttribute("data-amt-unit") === u;
      b.classList.toggle("on", on); b.setAttribute("aria-pressed", String(on));
    });
  }
  function amtStep(btn) {
    var box = btn.closest("[data-amt]"), dir = +btn.getAttribute("data-amt-step"), q = amtRead(box);
    var on = box.querySelector("[data-amt-unit].on");
    var nq = q ? stepQty(q, dir) : dir > 0 ? startQty(on ? on.getAttribute("data-amt-unit") : "") : null;
    if (nq) { amtShow(box, nq); buzz(); markDirty(); }
  }
  function amtUnit(btn) {
    var box = btn.closest("[data-amt]"), u = btn.getAttribute("data-amt-unit");
    box.querySelectorAll("[data-amt-unit]").forEach(function (b) {
      var on = b === btn;
      b.classList.toggle("on", on); b.setAttribute("aria-pressed", String(on));
    });
    if (u && !clean(box.querySelector("[data-amt-n]").value)) amtShow(box, startQty(u));
    markDirty();
  }

  // ── the sheet: every editor, the same way ────────────────────────────────
  // Slides up from the bottom on a phone, a panel in the middle of a desktop;
  // on <body>, not in the card (her backdrop-filter would trap position:fixed),
  // above everything. One at a time. Kinds:
  //   item    a list row's ⋯: name, how many, aisle, Remove, ☆ add to usuals
  //   want    a pantry thing onto the list: how much (with units)?
  //   usual   a usual: picture, name, usual amount, group, aisle
  //   group   a group of usuals: name, delete
  //   cook    a recipe to shop for: tick what's needed → Add N to the list
  //   recipe  the recipe editor: picture, name, ingredient rows, notes
  //   aisles  the order the list's aisles go in, per shop: which shop, then
  //           the aisles to drag (or ▲ ▼), Save and use
  //   order   one aisle's things, or one group of the pantry, to drag in order
  // Editors are drawn ONCE when opened (the other phone's changes can't wipe
  // what's being typed); cook shows live state and is repainted with
  // everything else (paintSheet). Unsaved typing asks before it's thrown away.
  var SH = null, SE = null;
  function sheetRoot() {
    if (SE) return SE;
    var el = document.createElement("div");
    el.className = "sh-scrim";
    el.hidden = true;
    el.innerHTML = '<div class="sh-sheet" role="dialog" aria-modal="true" aria-labelledby="sh-sheet-t">' +
      '<div class="sh-grip" aria-hidden="true"></div>' +
      '<div class="sh-sheet-h"><span class="sh-sheet-ic" aria-hidden="true"></span>' +
        '<span class="sh-sheet-tt"><b id="sh-sheet-t"></b><small></small></span>' +
        '<button type="button" class="sh-x" data-sheet-close aria-label="Close">' + I.x + '</button></div>' +
      '<div class="sh-sheet-b"></div><div class="sh-sheet-f"></div></div>';
    document.body.appendChild(el);
    el.addEventListener("pointerdown", gripDown);
    el.addEventListener("pointermove", gripMove);
    el.addEventListener("pointerup", gripUp);
    el.addEventListener("pointercancel", gripUp);
    SE = { root: el, sheet: el.firstElementChild, ic: el.querySelector(".sh-sheet-ic"), t: el.querySelector("#sh-sheet-t"),
      sub: el.querySelector(".sh-sheet-tt small"), body: el.querySelector(".sh-sheet-b"), foot: el.querySelector(".sh-sheet-f") };
    // A phone's keyboard covers the bottom of the screen without moving fixed
    // things, so the sheet sits above it (visualViewport) and never under it.
    if (window.visualViewport) {
      visualViewport.addEventListener("resize", fitSheet);
      visualViewport.addEventListener("scroll", fitSheet);
    }
    return SE;
  }
  function fitSheet() {
    if (!SE || !window.visualViewport) return;
    var vv = window.visualViewport, kb = Math.max(0, window.innerHeight - vv.height - vv.offsetTop);
    SE.root.style.setProperty("--kb", Math.round(kb) + "px");
    SE.root.style.setProperty("--vvh", Math.round(vv.height) + "px");
  }
  function openSheet(o) {
    var E = sheetRoot();
    SH = Object.assign({ dirty: false, closeArm: 0, arm: 0 }, o);
    E.sheet.setAttribute("data-kind", o.kind);
    E.ic.innerHTML = pic(o.icon);
    E.ic.hidden = !o.icon;
    E.t.textContent = o.title;
    E.sub.textContent = o.sub || "";
    E.sub.hidden = !o.sub;
    E.body.innerHTML = o.body;
    E.foot.innerHTML = o.foot || "";
    E.body.scrollTop = 0;
    E.root.hidden = false;
    document.documentElement.classList.add("sh-locked");
    fitSheet();
    void E.root.offsetWidth;
    E.root.classList.add("open");
    placeToast();
    var f = o.focus && E.body.querySelector(o.focus);
    if (f) f.focus();
    else if (matchMedia("(hover: hover)").matches) E.sheet.querySelector("[data-sheet-close]").focus();
  }
  function closeSheet(force) {
    if (!SH) return;
    if (SH.dirty && !force && Date.now() - SH.closeArm > 4000) {
      SH.closeArm = Date.now();
      say("Not saved yet — close again to throw the changes away");
      return;
    }
    SH = null;
    SE.root.classList.remove("open");
    placeToast();
    document.documentElement.classList.remove("sh-locked");
    setTimeout(function () { if (!SH) { SE.root.hidden = true; SE.body.innerHTML = ""; SE.foot.innerHTML = ""; } }, CALM ? 0 : 280);
    refresh();
  }
  function markDirty() { if (SH && SH.kind !== "cook" && SH.kind !== "want") SH.dirty = true; }
  function sheetErr(msg) {
    var e = SE.body.querySelector(".sh-err");
    if (!e) { e = document.createElement("div"); e.className = "sh-err"; SE.body.appendChild(e); }
    e.textContent = msg; e.hidden = false;
    e.scrollIntoView({ block: "nearest" });
  }
  // A destructive button that wants a second tap within 3 s.
  function armed(btn, label) {
    if (Date.now() - SH.arm < 3000) { SH.arm = 0; return true; }
    SH.arm = Date.now();
    var was = btn.textContent;
    btn.textContent = label; btn.classList.add("armed");
    setTimeout(function () { if (btn.isConnected) { btn.textContent = was; btn.classList.remove("armed"); } }, 3000);
    return false;
  }
  // The live sheets, on every render.
  function paintSheet(s) {
    if (!SH) return;
    if (SH.kind === "cook") {
      var r = recipe(s, SH.id);
      if (!r) { closeSheet(true); return; }
      D.paint(SE.body, cookBody(s, r));
      D.paint(SE.foot, cookFoot(r));
    }
  }

  // Who asked for how much — in a row's drop-down, and in its sheet. With two or more,
  // each can be voided (a mistake, or both of you remembering the same thing).
  function partsHtml(it) {
    var ps = it.parts || [], many = ps.length >= 2;
    return '<ul class="sh-parts">' + ps.map(function (p) {
      var who = p.by === WHO ? "You" : p.by || "Someone";
      return '<li><span><strong>' + esc(who) + '</strong> asked for ' + esc(p.qty || "one") +
          (p.from ? '<small>' + esc((icons[p.from] || "🍳") + " for " + p.from) + '</small>' : '') + '</span>' +
        (many ? '<button type="button" class="sh-btn ghost sm" data-part-void="' + esc(p.id) + '" aria-label="' + esc("Void " + who + "'s request") + '">' + I.x + 'Void</button>' : '') +
        '</li>';
    }).join("") + '</ul>';
  }

  // ── item: a list row's ⋯ ─────────────────────────────────────────────────
  function openItem(id) {
    var s = current(), it = byId(s, id);
    if (!it) return;
    var u = usualOf(s, it.name), cat = aisleOf(it.cat);
    openSheet({ kind: "item", id: id, cat: cat, icon: iconFor(it), title: it.name,
      sub: it.done ? "In the trolley" : AISLE[cat].label + (it.by && it.by !== WHO ? " · added by " + it.by : ""),
      body:
        field("What", '<input class="sh-in" data-f="name" maxlength="80" enterkeyhint="done" value="' + esc(it.name) + '">') +
        field("How many", amountHtml(it.qty)) +
        ((it.parts || []).length >= 2 ? field("Requests", '<div data-item-parts>' + partsHtml(it) + '</div>', isFlagged(it) ? "asked for more than once — void one, or set the amount" : "") : "") +
        field("Aisle", '<div class="sh-opts">' + aisleChips(cat) + '</div>'),
      foot: '<button type="button" class="sh-btn ghost bad" data-item-del>Remove</button>' +
        '<button type="button" class="sh-btn ghost" data-item-usual aria-pressed="' + !!u + '">' + (u ? "★ In the pantry" : "☆ Add to pantry") + '</button>' +
        '<button type="button" class="sh-btn go" data-item-save>Save</button>' });
  }
  function saveItem() {
    var it = byId(current(), SH.id);
    if (!it) { closeSheet(true); return; }
    var name = clean(SE.body.querySelector('[data-f="name"]').value), qty = amtRead(SE.body.querySelector("[data-amt]")), ch = {};
    if (name && name !== it.name) ch.name = name;
    if (qty !== (it.qty || "")) ch.qty = qty;
    if (SH.cat !== aisleOf(it.cat)) ch.cat = SH.cat;
    if (Object.keys(ch).length) edit(it.id, ch);
    closeSheet(true);
  }

  // ── a list to put in order: a grip to drag, ▲ ▼ to nudge ─────────────────
  // Every "put these in order" sheet draws its rows with this: the aisles (and
  // which shop), the things in one aisle, a group of the pantry. SH.order is
  // the keys in their order, SH.meta the row for each key ({icon, label,
  // small}). Moves stay in the sheet until Save.
  function orderHtml() {
    var o = SH.order, n = o.length;
    return '<ol class="sha-list" data-mv-list>' + o.map(function (k, i) {
      var m = SH.meta[k] || { label: k };
      return '<li class="sha-row' + (SH.moved === k ? " moved" : "") + '" data-mv-k="' + esc(k) + '">' +
        '<span class="sha-grip" data-mv-grip aria-hidden="true">' + I.grip + '</span>' +
        '<span class="sha-n">' + (i + 1) + '</span>' +
        (m.icon ? '<span class="sha-i" aria-hidden="true">' + pic(m.icon) + '</span>' : '') +
        '<span class="sha-t"><b>' + esc(m.label) + '</b>' + (m.small ? '<small>' + esc(m.small) + '</small>' : '') + '</span>' +
        '<button type="button" class="sha-mv" data-mv-up="' + i + '" aria-label="' + esc("Move " + m.label + " up") + '"' + (i ? '' : ' disabled') + '>' + I.up + '</button>' +
        '<button type="button" class="sha-mv" data-mv-down="' + i + '" aria-label="' + esc("Move " + m.label + " down") + '"' + (i < n - 1 ? '' : ' disabled') + '>' + I.down + '</button></li>';
    }).join("") + '</ol>';
  }
  function drawOrder(focus) {
    var box = SE.body.querySelector("[data-mv-box]");
    if (!box) return;
    box.innerHTML = orderHtml();
    var f = focus && box.querySelector(focus);
    if (f && !f.disabled) f.focus();
  }
  function moveRow(i, by) {
    var o = SH.order, j = i + by;
    if (j < 0 || j >= o.length) return;
    var c = o[i]; o[i] = o[j]; o[j] = c;
    SH.moved = c;
    moved();
    drawOrder('[data-mv-' + (by < 0 ? "up" : "down") + '="' + j + '"]');
  }
  // What a move means to the sheet it's in (the aisles sheet makes a shop).
  function moved() { if (SH.onMove) SH.onMove(); markDirty(); if (SH.kind === "aisles") saveLabel(); }

  // Dragging by the grip: the row is moved in the list as the finger passes
  // the rows above or below it, and the order is read back on letting go.
  // The capture is on the list, which stays put while its rows move.
  var DR = null;
  function gripDown(e) {
    var g = e.target.closest && e.target.closest("[data-mv-grip]");
    if (!g || !SH || !SH.order || (e.button && e.button > 0)) return;
    var list = g.closest("[data-mv-list]"), row = g.closest(".sha-row");
    if (!list || !row) return;
    e.preventDefault();
    try { list.setPointerCapture(e.pointerId); } catch (_) {}
    DR = { id: e.pointerId, list: list, row: row };
    row.classList.add("drag");
    list.classList.add("dragging");
    buzz();
  }
  function gripMove(e) {
    if (!DR || e.pointerId !== DR.id) return;
    e.preventDefault();
    var y = e.clientY, rows = DR.list.children;
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i];
      if (r === DR.row) continue;
      var b = r.getBoundingClientRect();
      if (y > b.top && y < b.bottom) {
        var after = y > b.top + b.height / 2;
        var before = DR.row.compareDocumentPosition(r) & Node.DOCUMENT_POSITION_FOLLOWING;
        // Only once the finger is past the middle of the row it's over.
        if (before && after) DR.list.insertBefore(DR.row, r.nextSibling);
        else if (!before && !after) DR.list.insertBefore(DR.row, r);
        break;
      }
    }
    // Near the sheet's top or bottom edge, scroll it along.
    var body = SE.body, bb = body.getBoundingClientRect();
    if (y < bb.top + 48) body.scrollTop -= 10;
    else if (y > bb.bottom - 48) body.scrollTop += 10;
  }
  function gripUp(e) {
    if (!DR || e.pointerId !== DR.id) return;
    var d = DR, keys = [];
    DR = null;
    Array.prototype.forEach.call(d.list.children, function (r) { keys.push(r.getAttribute("data-mv-k")); });
    var k = d.row.getAttribute("data-mv-k");
    if (keys.join("\u0001") !== SH.order.join("\u0001")) { SH.order = keys; SH.moved = k; moved(); buzz(); }
    drawOrder();
  }

  // ── aisle order, and shops: one named order per shop ────────────────────
  // Kit-Kat (2026-12-16): "save new aisle presets". Chips across the top
  // pick which order the sheet shows: the usual one (fixed), each shop of
  // hers, or + New shop. Moving anything on the usual one starts a new shop
  // for it. Save puts that order in use, on both phones (shops/save … use);
  // picking the usual one and saving goes back to it (shops/use "").
  function shopName(s) { var x = s.shop && shopById(s, s.shop); return x ? x.name : ""; }
  function shopById(s, id) { for (var i = 0; i < s.shops.length; i++) if (s.shops[i].id === id) return s.shops[i]; return null; }
  function usualOrder() { return AISLES.map(function (a) { return a[0]; }); }
  function fullOrder(o) { return aisleList({ aisles: o }).map(function (a) { return a[0]; }); }
  function openAisles() {
    var s = current();
    openSheet({ kind: "aisles", icon: "🛒", title: "Aisle order",
      sub: "The way you walk each shop. The list follows the one in use, on both phones.", body: "",
      foot: '<button type="button" class="sh-btn go" data-aisle-save>Save</button>' });
    SH.drafts = {};
    s.shops.forEach(function (x) { SH.drafts[x.id] = { id: x.id, name: x.name, order: fullOrder(x.order), known: true }; });
    SH.inUse = s.shop && SH.drafts[s.shop] ? s.shop : "";
    SH.meta = {};
    AISLES.forEach(function (a) { SH.meta[a[0]] = { icon: a[1], label: a[2] }; });
    var todo = {};
    s.items.forEach(function (it) { if (!it.done) todo[aisleOf(it.cat)] = (todo[aisleOf(it.cat)] || 0) + 1; });
    Object.keys(todo).forEach(function (c) { SH.meta[c].small = plural(todo[c], "thing", "things") + " on the list"; });
    SH.onMove = function () {
      if (SH.sel) { SH.drafts[SH.sel].order = SH.order; return; }
      // Moving the usual order starts a shop of your own.
      var d = newShop(SH.order);
      SH.sel = d.id;
      drawAisles();
    };
    pickShop(SH.inUse);
  }
  function newShop(order) {
    var id = rid();
    SH.drafts[id] = { id: id, name: "", order: order.slice(), known: false };
    return SH.drafts[id];
  }
  function pickShop(id) {
    SH.sel = id;
    SH.order = id ? SH.drafts[id].order : usualOrder();
    SH.moved = null;
    drawAisles();
  }
  function drawAisles() {
    var sel = SH.sel, d = sel && SH.drafts[sel];
    var chips = '<div class="sh-opts scroll" role="tablist" aria-label="Shops">' +
      chip("", "Usual order") +
      Object.keys(SH.drafts).map(function (id) { return chip(id, SH.drafts[id].name || "New shop"); }).join("") +
      '<button type="button" class="sh-opt add" data-shop-new>' + I.plus + 'New shop</button></div>';
    function chip(id, label) {
      var on = id === sel;
      return '<button type="button" class="sh-opt' + (on ? " on" : "") + '" role="tab" aria-selected="' + on + '" data-shop="' + id + '">' +
        esc(label) + (id === SH.inUse ? '<i>in use</i>' : '') + '</button>';
    }
    SE.body.innerHTML =
      field("Shop", chips) +
      (d ? '<div class="sha-shop"><input class="sh-in" data-shop-name maxlength="30" enterkeyhint="done" placeholder="Name this shop: Woolies, Coles…" ' +
          'aria-label="The shop\'s name" value="' + esc(d.name) + '">' +
          (d.known ? '<button type="button" class="sh-btn ghost bad sm" data-shop-del>Delete</button>' : '') + '</div>'
        : '<p class="sha-hint">The usual order. Move anything to start an order for a shop of your own.</p>') +
      '<div data-mv-box></div>';
    drawOrder();
    saveLabel();
    if (d && !d.known && !d.name) { var nm = SE.body.querySelector("[data-shop-name]"); if (nm) nm.focus(); }
  }
  function saveLabel() {
    var go = SE.foot.querySelector("[data-aisle-save]");
    if (go) go.textContent = SH.sel === SH.inUse && !SH.dirty ? "Done" : SH.sel ? "Save and use" : "Use the usual order";
  }
  function saveAisles() {
    var sel = SH.sel, d = sel && SH.drafts[sel], s = current();
    if (sel === SH.inUse && !SH.dirty) { closeSheet(true); return; }
    if (!d) {
      closeSheet(true);
      send("shops/use", { id: "" }, function (st) { st.shop = ""; st.aisles = []; });
      say("Back to the usual aisle order");
      return;
    }
    var name = clean(d.name) || nextShopName(s), order = d.order.slice();
    closeSheet(true);
    send("shops/save", { id: d.id, name: name, order: order, use: true }, function (st) {
      var x = shopById(st, d.id);
      if (x) { x.name = name; x.order = order.slice(); } else st.shops.push({ id: d.id, name: name, order: order.slice() });
      st.shop = d.id;
      st.aisles = order.slice();
    });
    say("The list follows " + name + " now");
  }
  function nextShopName(s) {
    var n = 1, names = {};
    s.shops.forEach(function (x) { names[x.name.toLowerCase()] = 1; });
    Object.keys(SH.drafts).forEach(function (id) { if (SH.drafts[id].name) names[SH.drafts[id].name.toLowerCase()] = 1; });
    while (names[(n === 1 ? "my shop" : "shop " + n)]) n++;
    return n === 1 ? "My shop" : "Shop " + n;
  }
  function deleteShop() {
    var d = SH.drafts[SH.sel];
    if (!d) return;
    closeSheet(true);
    send("shops/delete", { id: d.id }, function (st) {
      st.shops = st.shops.filter(function (x) { return x.id !== d.id; });
      if (st.shop === d.id) { st.shop = ""; st.aisles = []; }
    });
    say("Deleted " + (d.name || "that shop"));
  }

  // ── one aisle's things, in the order you pick them up ───────────────────
  // Remembered by name (spots/set), so the next time it's on the list it goes
  // back to the same place.
  function openAisleSort(cat) {
    var s = current(), a = AISLE[cat];
    var items = s.items.filter(function (it) { return !it.done && aisleOf(it.cat) === cat; })
      .sort(function (x, y) { return bySpot(s, x.name, y.name) || (x.at - y.at) || (x.id < y.id ? -1 : 1); });
    if (items.length < 2) return;
    openSheet({ kind: "order", icon: a.icon, title: a.label,
      sub: "The order you pick them up in. Remembered for next time, on both phones.",
      body: '<div data-mv-box></div>',
      foot: '<button type="button" class="sh-btn go" data-order-save>Save</button>' });
    SH.meta = {};
    SH.order = items.map(function (it) {
      SH.meta[it.id] = { icon: iconFor(it), label: it.name, small: it.qty || "" };
      return it.id;
    });
    var nameOf = {};    // the sheet is closed by the time this saves: keep what it needs here
    items.forEach(function (it) { nameOf[it.id] = it.name; });
    SH.save = function (order) {
      var names = order.map(function (id) { return nameOf[id]; });
      send("spots/set", { names: names }, function (st) { names.forEach(function (n, i) { st.spots[key(n)] = i; }); });
      say(a.label + ": in your order");
    };
    drawOrder();
  }

  // ── the pantry's order: one group's things ───────────────────────────────
  function pantrySection(s, gid) {
    var known = {};
    s.groups.forEach(function (g) { known[g.id] = 1; });
    return s.staples.slice().sort(usualSort).filter(function (x) { return gid === "none" ? !known[x.group] : x.group === gid; });
  }
  function openPantrySort(gid) {
    var s = current(), g = gid !== "none" && group(s, gid), rows = pantrySection(s, gid);
    if (rows.length < 2) return;
    openSheet({ kind: "order", icon: g ? groupIcon(g.name) : "🧺", title: g ? g.name : s.groups.length ? "No group" : "The pantry",
      sub: "The order they show in. On both phones.", body: '<div data-mv-box></div>',
      foot: '<button type="button" class="sh-btn go" data-order-save>Save</button>' });
    SH.meta = {};
    SH.order = rows.map(function (x) { SH.meta[x.id] = { icon: iconFor(x), label: x.name, small: x.qty || "" }; return x.id; });
    SH.save = function (order) {
      send("staples/order", { ids: order }, function (st) {
        var at = {};
        order.forEach(function (id, i) { at[id] = i; });
        st.staples = st.staples.map(function (x) { return at[x.id] != null ? Object.assign({}, x, { pos: at[x.id] }) : x; });
      });
      say("Pantry order saved");
    };
    drawOrder();
  }

  // ── a doubled-up row: Just one / Get both ────────────────────────────────
  // The biggest single ask — "just one" of the thing.
  function baseOf(q) { var p = parseQty(q || "1"); return p.n == null ? 0 : p.n * ({ kg: 1000, L: 1000 }[p.u] || 1); }
  function justOne(it) {
    var best = "", n = -1;
    (it.parts || []).forEach(function (p) { var b = baseOf(p.qty); if (b > n) { n = b; best = p.qty || ""; } });
    return best;
  }
  function flagFoot(it) {
    var n = it.parts.length;
    return '<button type="button" class="sh-btn ghost" data-flag-one>Just one · ' + esc(justOne(it) || "1") + '</button>' +
      '<button type="button" class="sh-btn go" data-flag-all>' + (n === 2 ? "Get both" : "Get all " + n) + ' · ' + esc(it.qty || String(n)) + '</button>';
  }

  // A row's drop-down: the requests behind it, and while it's undecided the
  // choice: Just one or Get both. Voiding down to one request closes it
  // (the row stops being a button).
  function dropHtml(it, flagged) {
    return '<div class="sh-drop">' + partsHtml(it) +
      (flagged ? '<div class="sh-drop-act">' + flagFoot(it) + '</div>' : '') + '</div>';
  }

  // ── the pantry: things you always keep in, in groups you make ────────────
  // Its own tab. Group chips filter it; each thing is a tile, and tapping it
  // (or its round +) ALWAYS asks how much first — a sheet with the amount and
  // its units, starting at the usual amount (rock: "it should always ask how
  // much you want"). It ticks for a moment once it's gone on. Something
  // already on the list gets a second request, flagged ⚑. "Edit" turns the
  // tiles into editors (tap one → its sheet) and offers + New group. NOT a
  // tracker — nothing here reflects the list. The server calls these
  // "staples" (the data predates the name).
  var U = null;
  function usualShell() {
    var host = D.$("sh-usuals");
    if (!host) return null;
    if (U && host.contains(U.root)) return U;
    host.innerHTML =
      '<div class="sh-pane-in">' + hero("pantry") +
        '<div class="sh-bar"><div class="sh-opts scroll" role="tablist" aria-label="Groups" data-u-filters></div>' +
          '<button type="button" class="sh-btn ghost sm" data-u-edit></button></div>' +
        '<div class="sht-list" data-u-list></div>' +
        '<div class="shx-foot" data-u-foot></div>' +
      '</div>';
    var root = host.firstElementChild;
    U = { root: root, filters: root.querySelector("[data-u-filters]"), editBtn: root.querySelector("[data-u-edit]"),
      list: root.querySelector("[data-u-list]"), foot: root.querySelector("[data-u-foot]") };
    return U;
  }
  // Her order first (staples/order, each usual's `pos`), then by aisle and name.
  function usualSort(a, b) {
    var x = a.pos, y = b.pos;
    if (x != null || y != null) {
      if (x == null) return 1;
      if (y == null) return -1;
      if (x !== y) return x - y;
    }
    return (RANK[aisleOf(a.cat)] - RANK[aisleOf(b.cat)]) || (a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1);
  }
  function usualTile(x) {
    var t = '<span class="sht-pic" aria-hidden="true">' + pic(iconFor(x)) + '</span>' +
      '<span class="sht-t"><b>' + esc(x.name) + '</b>' + (x.qty ? '<small>' + esc(x.qty) + '</small>' : '') + '</span>';
    if (ui.uEdit) {
      return '<div class="sht" role="listitem"><button type="button" class="sht-main" data-u-open="' + x.id + '" ' +
        'aria-label="' + esc("Change " + x.name) + '">' + t + '<span class="sht-ed" aria-hidden="true">' + I.pencil + '</span></button></div>';
    }
    var just = Date.now() - (ui.uJust[x.id] || 0) < 1600, ask = esc("Add " + x.name + " to the list — how much?");
    return '<div class="sht' + (just ? " got" : "") + '" role="listitem">' +
      '<button type="button" class="sht-main" data-u-want="' + x.id + '" aria-label="' + ask + '">' + t + '</button>' +
      '<button type="button" class="sht-add" data-u-want="' + x.id + '" aria-label="' + ask + '" tabindex="-1">' + (just ? I.tick : I.plus) + '</button></div>';
  }
  function drawUsuals(s) {
    var C = usualShell();
    if (!C) return;
    var all = s.staples.slice().sort(usualSort), groups = s.groups;
    var known = {}; groups.forEach(function (g) { known[g.id] = 1; });
    var loose = all.filter(function (x) { return !known[x.group]; });
    var f = ui.uGroup;
    if (f !== "all" && f !== "none" && !known[f]) f = ui.uGroup = "all";
    if (f === "none" && !loose.length) f = ui.uGroup = "all";

    function chip(id, label, n, icon) {
      return '<button type="button" class="sh-opt' + (f === id ? " on" : "") + '" role="tab" aria-selected="' + (f === id) + '" data-u-filter="' + id + '">' +
        (icon ? '<span aria-hidden="true">' + icon + '</span>' : '') + esc(label) + (n != null ? '<i>' + n + '</i>' : '') + '</button>';
    }
    D.paint(C.filters, (groups.length || loose.length < all.length ? chip("all", "All", all.length) : "") +
      groups.map(function (g) { return chip(g.id, g.name, all.filter(function (x) { return x.group === g.id; }).length, groupIcon(g.name)); }).join("") +
      (loose.length && groups.length ? chip("none", "No group", loose.length, "📦") : ""));
    D.paint(C.editBtn, ui.uEdit ? "Done" : I.pencil + "Edit");
    C.editBtn.classList.toggle("go", ui.uEdit);
    C.editBtn.hidden = !all.length && !groups.length;

    var secs = [];
    if (f === "all") {
      groups.forEach(function (g) { secs.push([g, all.filter(function (x) { return x.group === g.id; })]); });
      if (loose.length) secs.push([{ id: "none", name: groups.length ? "No group" : "" }, loose]);
    } else if (f === "none") secs.push([{ id: "none", name: "" }, loose]);
    else secs.push([group(s, f), all.filter(function (x) { return x.group === f; })]);
    var html = !all.length && !groups.length
      ? '<div class="shx-empty"><span aria-hidden="true">🧺</span><b>The pantry\'s empty</b>Save what you buy all the time — 300mL cream, 250g butter, ' +
        'toilet paper — and it\'s one tap onto the list.</div>'
      : secs.map(function (sec) {
        var g = sec[0], rows = sec[1];
        if (!rows.length && !ui.uEdit) return "";
        // In Edit, every group can be put in order (Kit-Kat, 2026-12-16).
        var sortable = ui.uEdit && rows.length > 1;
        var head = (f === "all" && g.name) || (f !== "all" && ui.uEdit && g.id !== "none") || sortable
          ? '<div class="sht-h"><span class="sht-h-i" aria-hidden="true">' + (g.id === "none" ? "📦" : groupIcon(g.name)) + '</span>' +
            '<span>' + esc(g.name || (groups.length ? "No group" : "Everything")) + '</span><b>' + rows.length + '</b>' +
            (sortable ? '<button type="button" class="sh-btn ghost sm" data-u-sort="' + g.id + '">' + I.order + 'Order</button>' : '') +
            (ui.uEdit && g.id !== "none" ? '<button type="button" class="sh-btn ghost sm" data-g-open="' + g.id + '">' + I.pencil + 'Rename</button>' : '') + '</div>'
          : '';
        return '<div class="sht-sec">' + head + (rows.length
          ? '<div class="sht-grid" role="list">' + rows.map(usualTile).join("") + '</div>'
          : '<div class="shx-none">Nothing in this group yet.</div>') + '</div>';
      }).join("");
    D.paint(C.list, html);
    D.paint(C.foot,
      (ui.uEdit ? '<button type="button" class="sh-btn ghost" data-g-new>' + I.plus + 'New group</button>' : '') +
      '<button type="button" class="sh-btn" data-u-new>' + I.plus + 'Add to the pantry</button>');
  }
  // Put a usual on the list at the amount given ("" = just the thing).
  function addUsual(x, qty) {
    if (/^1$/.test(qty)) qty = ""; // one, unitless, is just the thing
    var r = addItems([{ name: x.name, qty: qty, cat: x.cat && x.cat !== "other" ? x.cat : undefined }]);
    var what = (qty ? qty + " " : "") + x.name;
    ui.uJust[x.id] = Date.now();
    setTimeout(refresh, 1700);
    if (r.fresh.length) say("Added " + what + " to the list", { undo: function () { remove(r.fresh, "Took " + x.name + " back off"); } });
    else if (r.asks.length) {
      var a = r.asks[0];
      say(x.name + " was already on the list — your request is on it too ⚑", { undo: function () { voidPart(a.item, a.part, true); } });
    }
    buzz();
  }

  // ── want: a pantry thing, onto the list — how much? ──────────────────────
  function asked(it) {
    var ps = it.parts && it.parts.length ? it.parts : [{ by: it.by, qty: it.qty }];
    return ps.map(function (p) { return (p.by === WHO ? "you" : p.by || "someone") + " (" + (p.qty || "1") + ")"; }).join(", ");
  }
  function openWant(id) {
    var s = current(), x = usual(s, id);
    if (!x) return;
    var on = onList(s, x.name), g = group(s, x.group);
    openSheet({ kind: "want", id: id, icon: iconFor(x), title: x.name, sub: g ? g.name : "From the pantry",
      body: field("How much", amountHtml(x.qty || ""), x.qty ? "usually " + x.qty : "") +
        (on ? '<div class="sh-note warn">' + I.flag + '<span><b>Already on the list' + (on.qty ? " — " + esc(on.qty) : "") + '</b>' +
          'Asked for by ' + esc(asked(on)) + '. This adds your request to it, and flags it ⚑ so whoever\'s shopping can check.</span></div>' : ''),
      foot: '<button type="button" class="sh-btn ghost" data-want-edit>' + I.pencil + 'Edit</button>' +
        '<button type="button" class="sh-btn go" data-want-add>' + (on ? "Add my request" : "Add to list") + '</button>' });
  }

  // ── usual: its sheet ─────────────────────────────────────────────────────
  function groupChips(s, sel) {
    return '<button type="button" class="sh-opt' + (!sel ? " on" : "") + '" data-u-group="" aria-pressed="' + !sel + '">None</button>' +
      s.groups.map(function (g) {
        return '<button type="button" class="sh-opt' + (sel === g.id ? " on" : "") + '" data-u-group="' + g.id + '" aria-pressed="' + (sel === g.id) + '">' + esc(g.name) + '</button>';
      }).join("") +
      '<button type="button" class="sh-opt add" data-g-inline>' + I.plus + 'New group</button>';
  }
  function picGrid(list, sel, attr, auto) {
    return (auto ? '<button type="button" class="auto' + (!sel ? " on" : "") + '" ' + attr + '="">Auto</button>' : '') +
      list.map(function (e) { return '<button type="button"' + (sel === e ? ' class="on"' : '') + ' ' + attr + '="' + esc(e) + '">' + pic(e) + '</button>'; }).join("");
  }
  function openUsual(id, preset) {
    var s = current(), x = id ? usual(s, id) : null;
    var d = x ? Object.assign({}, x) : { id: rid(), name: "", qty: "", cat: "", icon: "", group: preset || "" };
    openSheet({ kind: "usual", id: d.id, isNew: !x, draft: d, cat: x ? aisleOf(x.cat) : "",
      icon: x ? iconFor(x) : "🧺", title: x ? x.name : "Add to the pantry", sub: x ? "In the pantry" : "Something you buy all the time",
      body:
        '<div class="sh-ident"><button type="button" class="sh-pic" data-u-pic aria-expanded="false" aria-label="Change the picture">' + pic(iconFor(d)) + '</button>' +
          '<input class="sh-in" data-f="name" maxlength="80" enterkeyhint="done" autocapitalize="sentences" placeholder="What is it? — e.g. thickened cream" value="' + esc(d.name) + '"></div>' +
        '<div class="sh-picgrid" data-u-pics hidden>' + picGrid(STAPLE_ICONS, d.icon, "data-u-seticon", true) + '</div>' +
        field("Usual amount", amountHtml(d.qty), "what + puts on the list") +
        field("Group", '<div class="sh-opts" data-u-groups>' + groupChips(s, d.group) + '</div>' +
          '<div class="sh-inline" data-g-row hidden><input class="sh-in" data-g-name maxlength="40" placeholder="Group name — e.g. Baking" enterkeyhint="done">' +
          '<button type="button" class="sh-btn" data-g-make>Add</button></div>') +
        field("Aisle", '<div class="sh-opts">' + aisleChips(x ? aisleOf(x.cat) : "") + '</div>', x ? "" : "worked out from the name if you leave it"),
      foot: (x ? '<button type="button" class="sh-btn ghost bad" data-u-del>Delete</button>' : '') +
        '<button type="button" class="sh-btn go" data-u-save>' + (x ? "Save" : "Add to pantry") + '</button>',
      focus: x ? null : '[data-f="name"]' });
  }
  function saveUsualSheet() {
    var d = SH.draft, name = clean(SE.body.querySelector('[data-f="name"]').value);
    if (!name) { sheetErr("Give it a name."); SE.body.querySelector('[data-f="name"]').focus(); return; }
    var u = { id: d.id, name: cap(name), qty: amtRead(SE.body.querySelector("[data-amt]")), cat: SH.cat || categorise(name),
      icon: d.icon || "", group: d.group || "" };
    var isNew = SH.isNew;
    saveUsual(u);
    closeSheet(true);
    say(isNew ? "Added " + u.name + " to the pantry" : "Saved " + u.name);
  }

  // ── group: its sheet ─────────────────────────────────────────────────────
  function openGroup(id) {
    var s = current(), g = id ? group(s, id) : null;
    var members = g ? s.staples.filter(function (x) { return x.group === g.id; }) : [];
    openSheet({ kind: "group", id: g ? g.id : rid(), isNew: !g, icon: "🗂️", title: g ? g.name : "New group",
      sub: g ? plural(members.length, "thing", "things") : "Fridge, Baking, Cleaning… whatever suits",
      body: field("Name", '<input class="sh-in" data-f="name" maxlength="40" enterkeyhint="done" placeholder="e.g. Baking" value="' + esc(g ? g.name : "") + '">') +
        (members.length ? field("In it", '<div class="sh-mini">' + members.map(function (x) {
          return '<span>' + pic(iconFor(x)) + ' ' + esc(x.name) + '</span>'; }).join("") + '</div>', "deleting the group keeps these, with no group") : ""),
      foot: (g ? '<button type="button" class="sh-btn ghost bad" data-g-del>Delete group</button>' : '') +
        '<button type="button" class="sh-btn go" data-g-save>' + (g ? "Save" : "Create group") + '</button>',
      focus: g ? null : '[data-f="name"]' });
  }

  // ── the recipe book ──────────────────────────────────────────────────────
  // Its own tab: a tile per recipe in the colour of its food, its ingredients
  // as a strip of pictures, ✓ n when some are already on the list. Tap one →
  // its cook sheet (tick what's needed, add it to the list); + New → the editor.
  var R = null;
  function recipeShell() {
    var host = D.$("sh-recipes");
    if (!host) return null;
    if (R && host.contains(R.root)) return R;
    host.innerHTML =
      '<div class="sh-pane-in">' + hero("recipes") +
        '<div class="sh-bar">' +
          '<label class="sh-find">' + I.search + '<input class="sh-in" type="search" placeholder="Find a recipe" aria-label="Find a recipe or an ingredient"></label>' +
          '<button type="button" class="sh-btn go" data-r-new>' + I.plus + 'New</button>' +
        '</div>' +
        '<div class="shc-grid" data-r-list></div>' +
      '</div>';
    var root = host.firstElementChild;
    R = { root: root, bar: root.querySelector(".sh-bar"), find: root.querySelector(".sh-find input"), list: root.querySelector("[data-r-list]") };
    R.find.addEventListener("input", function () { ui.find = R.find.value; refresh(); });
    return R;
  }
  function recipeTile(s, r) {
    var icon = r.icon || "🍽️", have = cooks(s, r), pics = [];
    r.ingredients.filter(function (g) { return !g.skip; }).concat(r.ingredients.filter(function (g) { return g.skip; })).forEach(function (g) {
      var p = iconFor(g);
      if (pics.indexOf(p) < 0) pics.push(p);
    });
    var more = r.ingredients.length - Math.min(5, pics.length);
    return '<button type="button" class="shc" data-r-open="' + r.id + '" style="--fh:' + foodHue(icon, r.name) + '" ' +
      'aria-label="' + esc(r.name + " — " + plural(r.ingredients.length, "ingredient", "ingredients") + (have ? ", on the list " + onceOr(have) : "")) + '">' +
      '<span class="shc-big" aria-hidden="true">' + esc(icon) + '</span>' +
      '<span class="shc-plate" aria-hidden="true">' + esc(icon) + '</span>' +
      '<b>' + esc(r.name) + '</b>' +
      '<span class="shc-strip" aria-hidden="true">' + pics.slice(0, 5).map(pic).join("") + (more > 0 ? '<i>+' + more + '</i>' : '') + '</span>' +
      (have ? '<span class="shc-on" aria-hidden="true">' + I.cart + have + '</span>' : '') + '</button>';
  }
  function drawRecipes(s) {
    var C = recipeShell();
    if (!C) return;
    var q = key(ui.find), rs = s.recipes;
    C.bar.classList.toggle("many", rs.length > 4 || !!ui.find);
    var shown = q ? rs.filter(function (r) {
      return key(r.name).indexOf(q) >= 0 || r.ingredients.some(function (g) { return key(g.name).indexOf(q) >= 0; });
    }) : rs;
    D.paint(C.list, !rs.length
      ? '<div class="shx-empty"><span aria-hidden="true">📖</span><b>No recipes yet</b>Add the meals you cook most — then one tap puts everything they need on the list.</div>'
      : !shown.length ? '<div class="shx-none">Nothing matches “' + esc(ui.find) + '”.</div>'
      : shown.map(function (r) { return recipeTile(s, r); }).join(""));
  }

  // ── the tabs ─────────────────────────────────────────────────────────────
  var TABS = [["list", "🛒", "List"], ["pantry", "🧺", "Pantry"], ["recipes", "📖", "Recipes"]];
  var TAB_IX = { list: 0, pantry: 1, recipes: 2 };
  function drawTabs(s) {
    if (!L) return;
    var left = s.items.filter(function (i) { return !i.done; }).length;
    L.tabs.forEach(function (b) {
      var k = b.getAttribute("data-sh-tab"), on = k === ui.tab, n = b.querySelector("[data-sh-tab-n]");
      b.classList.toggle("on", on);
      b.setAttribute("aria-selected", String(on));
      b.tabIndex = on ? 0 : -1;
      var txt = k === "list" && left ? String(left) : "";
      if (n.textContent !== txt) n.textContent = txt;
    });
    L.panes.forEach(function (p) { p.hidden = p.getAttribute("data-pane") !== ui.tab; });
  }
  // The trolley bar, under the list's heading: how far through the shop you are.
  function drawProg(s) {
    if (!L) return;
    var all = s.items.length, got = s.items.filter(function (i) { return i.done; }).length;
    L.prog.classList.toggle("all", !!all && got === all);
    D.paint(L.prog, !all ? '<span class="sh-prog-t">Nothing on it yet — add something below</span>' :
      '<span class="sh-prog-t">' + (got === all ? "All " + all + " in the trolley ✓" : '<b>' + got + '</b> of ' + all + ' in the trolley') + '</span>' +
      '<span class="sh-prog-bar" role="progressbar" aria-valuemin="0" aria-valuemax="' + all + '" aria-valuenow="' + got + '" aria-label="In the trolley">' +
        '<i style="width:' + Math.round(got / all * 100) + '%"></i></span>');
  }
  function setTab(k) {
    if (k === ui.tab || TAB_IX[k] == null || !L) return;
    var back = TAB_IX[k] < TAB_IX[ui.tab];
    ui.tab = k;
    if (k !== "pantry") ui.uEdit = false;
    if (ui.step) stepFor(null);
    try { sessionStorage.setItem("sh-tab", k); } catch (_) {}
    render(); // now, so the pane is there to slide in
    var pane = L.root.querySelector('[data-pane="' + k + '"]');
    anim(pane, [{ transform: "translateX(" + (back ? -36 : 36) + "px)", opacity: 0 }, { transform: "none", opacity: 1 }], 280);
    // Switching from far down the list: bring the tabs (and the new tab's top) back into view.
    var bar = L.root.querySelector(".sh-tabs"), top = bar.getBoundingClientRect().top;
    if (top < 0) bar.scrollIntoView({ block: "start", behavior: CALM ? "auto" : "smooth" });
  }
  // A swipe across the card goes to the next tab (phones). Passive listeners
  // only — it never blocks scrolling — and it gives up the moment the finger
  // moves more up/down than across, or starts on something that scrolls
  // sideways itself (the group chips) or takes text.
  function swipe(root) {
    var x0 = 0, y0 = 0, t0 = 0, live = false, dead = true, pane = null;
    function lean(dx) {
      if (!pane || CALM) return;
      var edge = (dx > 0 && TAB_IX[ui.tab] === 0) || (dx < 0 && TAB_IX[ui.tab] === TABS.length - 1);
      pane.style.transform = "translateX(" + Math.max(-60, Math.min(60, dx * (edge ? 0.12 : 0.3))) + "px)";
    }
    function settle() {
      if (!pane) return;
      var p = pane; pane = null;
      if (!p.style.transform) return;
      p.style.transition = "transform 0.2s cubic-bezier(.2,.7,.2,1)";
      p.style.transform = "";
      setTimeout(function () { p.style.transition = ""; }, 220);
    }
    root.addEventListener("touchstart", function (e) {
      var t = e.target;
      dead = e.touches.length !== 1 || !!(t.closest && t.closest("input, textarea, select, .sh-opts.scroll, .sh-stepper, .sh-tabs, .sh-addx"));
      if (dead) return;
      live = false;
      x0 = e.touches[0].clientX; y0 = e.touches[0].clientY; t0 = Date.now();
      pane = root.querySelector('[data-pane="' + ui.tab + '"]');
    }, { passive: true });
    root.addEventListener("touchmove", function (e) {
      if (dead) return;
      var dx = e.touches[0].clientX - x0, dy = e.touches[0].clientY - y0;
      if (!live) {
        if (Math.abs(dy) > 10 && Math.abs(dy) >= Math.abs(dx)) { dead = true; settle(); return; }
        if (Math.abs(dx) > 14) live = true;
      }
      if (live) lean(dx);
    }, { passive: true });
    root.addEventListener("touchend", function (e) {
      if (dead) return;
      dead = true;
      var t = e.changedTouches[0], dx = t.clientX - x0, dy = t.clientY - y0, quick = Date.now() - t0 < 350;
      var go = live && Math.abs(dx) > 1.5 * Math.abs(dy) && (Math.abs(dx) > 70 || (quick && Math.abs(dx) > 40));
      var next = go && TABS[TAB_IX[ui.tab] + (dx < 0 ? 1 : -1)];
      if (!next) { settle(); return; }
      if (pane) { pane.style.transform = ""; pane = null; }
      setTab(next[0]);
      buzz();
    }, { passive: true });
    root.addEventListener("touchcancel", function () { dead = true; settle(); }, { passive: true });
  }

  // ── cook: a recipe, to shop for ──────────────────────────────────────────
  // Everything ticked to start; untick what's in the cupboard. What's already
  // on the list says so — adding it adds to it, and the list flags it ⚑ so
  // whoever's shopping decides if both lots are really needed.
  function openCook(id) {
    var s = current(), r = recipe(s, id);
    if (!r) return;
    // Opened empty, then painted: cookBody reads SH.off, which is the new sheet's.
    var off = {};
    r.ingredients.forEach(function (g, i) { if (g.skip) off[i] = true; }); // usually have: unticked to start
    openSheet({ kind: "cook", id: id, off: off, icon: r.icon || "🍽️", title: r.name,
      sub: plural(r.ingredients.length, "ingredient", "ingredients") + (r.used ? " · added " + onceOr(r.used) + " so far" : ""),
      body: "", foot: "" });
    paintSheet(s);
  }
  function cookBody(s, r) {
    if (SH.have) return haveBody(r);
    function row(g, i) {
      var on = !SH.off[i], have = onList(s, g.name);
      // Only the circle ticks, as on the list.
      return '<div class="shx-check' + (on ? " on" : "") + (g.skip ? " have" : "") + '" role="listitem">' +
        '<button type="button" class="shx-tick" data-cook-ing="' + i + '" aria-pressed="' + on + '" aria-label="' +
          esc((on ? "Adding " : "Not adding ") + g.name + ", tap to change") + '"><span class="sh-box" aria-hidden="true">' + I.check + '</span></button>' +
        '<span class="shx-pic sm" aria-hidden="true">' + pic(iconFor(g)) + '</span>' +
        '<span class="shx-t"><b>' + esc(g.name) + '</b>' +
          (have && on ? '<small class="warn">' + I.flag + 'On the list' + (have.qty ? ' · ' + esc(have.qty) : '') + ' — this adds to it</small>'
            : g.skip ? '<small>' + (on ? "Adding it this time" : "Tick it if you\'ve run out") + '</small>' : '') + '</span>' +
        (g.qty ? '<span class="sh-qty">' + esc(g.qty) + '</span>' : '') + '</div>';
    }
    var main = "", kept = "";
    r.ingredients.forEach(function (g, i) { if (g.skip) kept += row(g, i); else main += row(g, i); });
    var n = cooks(s, r);
    // The "usually have" heading is always there, with its Edit, so there's
    // a way in even before anything has been put in it.
    var keptH = '<div class="sh-have-h"><span aria-hidden="true">🫙</span>Usually have — not added' +
      '<button type="button" class="sh-have-edit" data-have-edit aria-label="Edit what you usually have for this recipe">' + I.pencil + 'Edit</button></div>';
    return (n ? '<p class="sh-on-already">' + I.cart + '<span>On the list ' + onceOr(n) + ' — adding it again adds to it.</span></p>' : '') +
      '<p class="sh-lede">Untick anything that\'s already in the cupboard.</p>' +
      (main ? '<div class="shx-list" role="list">' + main + '</div>' : '') +
      keptH + (kept ? '<div class="shx-list" role="list">' + kept + '</div>'
        : '<p class="sh-have-none">Nothing yet. Edit to pick what you always have in, like spices or oil.</p>') +
      (r.note ? '<div class="sh-note">' + noteHtml(r.note) + '</div>' : '');
  }
  // Editing "usually have" from the cook sheet (rock, 2026-12-16: "an edit
  // for that section"): every ingredient in one of two lists, a button on
  // each to move it across. SH.have is the draft, {index: true} for usually
  // have; nothing is saved until Save, and closing with changes asks first.
  function haveBody(r) {
    var d = SH.have;
    function row(g, i) {
      var skip = !!d[i];
      return '<div class="shx-check sh-have-row' + (skip ? " have" : " on") + '" role="listitem">' +
        '<span class="shx-pic sm" aria-hidden="true">' + pic(iconFor(g)) + '</span>' +
        '<span class="shx-t"><b>' + esc(g.name) + '</b>' + (g.qty ? '<small>' + esc(g.qty) + '</small>' : '') + '</span>' +
        '<button type="button" class="sh-btn ghost sm sh-have-mv" data-have-flip="' + i + '" aria-label="' +
          esc(skip ? g.name + ": usually have it. Tap to buy it with the recipe" : g.name + ": bought with the recipe. Tap if you usually have it") + '">' +
          (skip ? I.plus + 'Buy it' : '<span aria-hidden="true">🫙</span>Have it') + '</button></div>';
    }
    var main = "", kept = "";
    r.ingredients.forEach(function (g, i) { if (d[i]) kept += row(g, i); else main += row(g, i); });
    return '<p class="sh-lede">Move what you always have in to <b>Usually have</b>. Those stay off the list, unless you tick one when you\'ve run out.</p>' +
      '<div class="sh-have-h"><span aria-hidden="true">🛒</span>Bought with it</div>' +
      (main ? '<div class="shx-list" role="list">' + main + '</div>' : '<p class="sh-have-none">Nothing. It\'s all in Usually have.</p>') +
      '<div class="sh-have-h"><span aria-hidden="true">🫙</span>Usually have — not added</div>' +
      (kept ? '<div class="shx-list" role="list">' + kept + '</div>' : '<p class="sh-have-none">Nothing yet. Tap Have it on anything you always have in.</p>');
  }
  function haveChanged(r) {
    return r.ingredients.some(function (g, i) { return !!g.skip !== !!SH.have[i]; });
  }
  function haveStart(r) {
    SH.have = {};
    r.ingredients.forEach(function (g, i) { if (g.skip) SH.have[i] = true; });
    SE.body.scrollTop = 0;
    refresh();
  }
  function haveEnd() {
    SH.have = null;
    SH.dirty = false;
    SE.body.scrollTop = 0;
    refresh();
  }
  function haveSave(r) {
    if (!haveChanged(r)) { haveEnd(); return; }
    var rec = { id: r.id, name: r.name, icon: r.icon || "🍽️", note: r.note || "",
      ingredients: r.ingredients.map(function (g, i) {
        var o = { name: g.name, qty: g.qty || "", cat: g.cat || categorise(g.name) };
        if (SH.have[i]) o.skip = true;
        return o;
      }) };
    if (r.used) rec.used = r.used;
    var n = rec.ingredients.filter(function (g) { return g.skip; }).length;
    saveRecipe(rec);
    // What's ticked to buy this time starts again from the new "usually have".
    SH.off = {};
    rec.ingredients.forEach(function (g, i) { if (g.skip) SH.off[i] = true; });
    haveEnd();
    say(n ? "Saved. Usually have: " + plural(n, "thing", "things") : "Saved. Everything gets bought with it");
  }
  function cookFoot(r) {
    if (SH.have) {
      return '<button type="button" class="sh-btn ghost" data-have-cancel>Cancel</button>' +
        '<button type="button" class="sh-btn go" data-have-save>' + (haveChanged(r) ? "Save" : "Done") + '</button>';
    }
    var n = r.ingredients.filter(function (g, i) { return !SH.off[i]; }).length;
    return '<button type="button" class="sh-btn ghost" data-cook-edit>' + I.pencil + 'Edit recipe</button>' +
      '<button type="button" class="sh-btn ghost" data-cook-all>' + (mainOn(r) ? "None" : "All") + '</button>' +
      '<button type="button" class="sh-btn go" data-cook-add' + (n ? "" : " disabled") + '>' + (n ? "Add " + n + " to the list" : "Nothing ticked") + '</button>';
  }

  // Undo a recipe's add: what it put on the list comes off, and what it added
  // to (a second request on something already there) loses that request — so
  // the recipe's count goes back down too.
  function uncook(res, name) {
    res.asks.forEach(function (a) { voidPart(a.item, a.part, true); });
    if (res.fresh.length) remove(res.fresh, "Took " + name + " back off");
    else say("Took " + name + " back off");
  }

  // A recipe's note, with its links tappable (where the recipe came from).
  function noteHtml(t) {
    return esc(t).replace(/https?:\/\/[^\s<]+/g, function (u) {
      var href = u.replace(/[.,;)]+$/, ""), rest = u.slice(href.length);
      return '<a href="' + href + '" target="_blank" rel="noopener noreferrer">' + href.replace(/^https?:\/\/(?:www\.)?/, "").replace(/\/$/, "") + '</a>' + rest;
    });
  }
  // All / None only touch what you'd normally buy; the "usually have" ones
  // change one tap at a time.
  function mainOn(r) { return r.ingredients.every(function (g, i) { return g.skip || !SH.off[i]; }); }

  // ── recipe: the editor ───────────────────────────────────────────────────
  // A row per ingredient (picture, name, amount — tap to change, × to drop);
  // under them a composer: what it is, − amount + and the unit, Add. "300ml
  // cream" typed straight into the name works too, and a whole list can be
  // pasted in one go.
  function openRecipeEditor(id) {
    var s = current(), r = id ? recipe(s, id) : null;
    var d = r ? { id: r.id, name: r.name, icon: r.icon || "🍝", note: r.note || "", used: r.used,
      ingredients: r.ingredients.map(function (g) { return Object.assign({}, g); }) }
      : { id: rid(), name: "", icon: "🍝", note: "", ingredients: [] };
    openSheet({ kind: "recipe", id: d.id, isNew: !r, draft: d, ingEdit: -1, icon: "📝",
      title: r ? "Edit recipe" : "New recipe", sub: r ? r.name : "Name it, then add what it needs",
      body:
        '<div class="sh-ident"><button type="button" class="sh-pic" data-r-pic aria-expanded="false" aria-label="Change the picture">' + esc(d.icon) + '</button>' +
          '<input class="sh-in" data-f="name" maxlength="80" enterkeyhint="next" autocapitalize="sentences" placeholder="What\'s it called?" value="' + esc(d.name) + '"></div>' +
        '<div class="sh-picgrid" data-r-pics hidden>' + picGrid(EMOJI, d.icon, "data-r-seticon", false) + '</div>' +
        '<div class="sh-field"><span class="sh-label">Ingredients <i data-ing-count></i></span>' +
          '<p class="sh-hint" data-ing-hint>Ticked ones go on the list. Untick what you always have — spices, sauces, oil.</p>' +
          '<div class="shx-list" role="list" data-ing-list></div>' +
          '<div class="sh-compose" data-ing-compose>' +
            '<span class="sh-compose-h">' + I.plus + 'Add an ingredient</span>' +
            '<input class="sh-in" data-ing-name maxlength="80" enterkeyhint="done" autocapitalize="sentences" placeholder="What — e.g. thickened cream">' +
            amountHtml("", "How much") +
            '<button type="button" class="sh-btn go" data-ing-add>' + I.plus + 'Add ingredient</button>' +
          '</div>' +
          '<button type="button" class="sh-link" data-ing-paste>Paste a whole list instead</button>' +
          '<div class="sh-paste" data-ing-pastebox hidden>' +
            '<textarea class="sh-in" rows="6" placeholder="One a line — straight from a recipe site is fine:&#10;500g chicken thighs&#10;1 1/4 cups (300 ml) cream&#10;2 Tbsp olive oil&#10;Spoons of things and oils/spices come in as &quot;usually have&quot;."></textarea>' +
            '<button type="button" class="sh-btn" data-ing-paste-go>Add these</button>' +
          '</div>' +
        '</div>' +
        field("Notes", '<textarea class="sh-in" data-f="note" rows="3" maxlength="600" placeholder="Serves 4 · white wine always makes it better">' + esc(d.note) + '</textarea>', "optional"),
      foot: (r ? '<button type="button" class="sh-btn ghost bad" data-r-del>Delete</button>' : '') +
        '<button type="button" class="sh-btn go" data-r-save>' + (r ? "Save" : "Save recipe") + '</button>',
      focus: r ? null : '[data-f="name"]' });
    paintIngredients();
  }
  function paintIngredients(focusIdx) {
    var d = SH.draft, box = SE.body.querySelector("[data-ing-list]");
    SE.body.querySelector("[data-ing-count]").textContent = d.ingredients.length ? String(d.ingredients.length) : "";
    SE.body.querySelector("[data-ing-hint]").hidden = !d.ingredients.length;
    box.innerHTML = !d.ingredients.length ? '<div class="shx-none">Nothing yet — add the first one below.</div>' :
      d.ingredients.map(function (g, i) {
        if (SH.ingEdit === i) {
          return '<div class="shx-ed" role="listitem" data-ing-row="' + i + '">' +
            '<input class="sh-in" data-ing-ename maxlength="80" enterkeyhint="done" aria-label="Ingredient" value="' + esc(g.name) + '">' +
            amountHtml(g.qty, "How much") +
            '<div class="sh-act"><button type="button" class="sh-btn ghost bad sm" data-ing-del="' + i + '">Remove</button>' +
              '<button type="button" class="sh-btn go sm" data-ing-done>Done</button></div></div>';
        }
        return '<div class="shx-row' + (g.skip ? " have" : "") + '" role="listitem" data-ing-row="' + i + '">' +
          '<button type="button" class="shx-tick' + (g.skip ? "" : " on") + '" data-ing-skip="' + i + '" aria-pressed="' + !g.skip + '" ' +
            'aria-label="' + esc(g.skip ? g.name + ": usually have it — tap to buy it with the recipe" : g.name + ": bought with the recipe — tap if you usually have it") + '">' +
            '<span class="sh-box" aria-hidden="true">' + I.check + '</span></button>' +
          '<button type="button" class="shx-main" data-ing-edit="' + i + '" aria-label="' + esc("Change " + g.name) + '">' +
            '<span class="shx-pic sm" aria-hidden="true">' + pic(iconFor(g)) + '</span><span class="shx-t"><b>' + esc(g.name) + '</b>' +
            (g.skip ? '<small class="sh-have"><span aria-hidden="true">🫙</span>Usually have — not added</small>' : '') + '</span>' +
            (g.qty ? '<span class="sh-qty">' + esc(g.qty) + '</span>' : '') + '</button>' +
          '<button type="button" class="shx-btn del" data-ing-del="' + i + '" aria-label="' + esc("Drop " + g.name) + '">' + I.x + '</button></div>';
      }).join("");
    if (focusIdx != null) { var f = box.querySelector('[data-ing-row="' + focusIdx + '"] [data-ing-ename]'); if (f) f.focus(); }
  }
  // The open row's edits, back into the draft.
  function commitIng() {
    var i = SH.ingEdit, row = i >= 0 && SE.body.querySelector('[data-ing-row="' + i + '"]');
    if (!row) return;
    var g = SH.draft.ingredients[i], name = clean(row.querySelector("[data-ing-ename]").value);
    if (name) { g.name = cap(name); g.cat = categorise(name); }
    g.qty = amtRead(row.querySelector("[data-amt]"));
    SH.ingEdit = -1;
  }
  function addIngredient() {
    var c = SE.body.querySelector("[data-ing-compose]"), inp = c.querySelector("[data-ing-name]"), raw = clean(inp.value);
    if (!raw) { inp.focus(); c.classList.remove("nudge"); void c.offsetWidth; c.classList.add("nudge"); return; }
    var amt = amtRead(c.querySelector("[data-amt]")), p = parse(raw, true) || { name: cap(raw), qty: "" };
    var g = { name: p.name, qty: amt || p.qty, cat: categorise(p.name) };
    if (p.kitchen || longLife(p.name)) { g.skip = true; if (!amt) g.qty = ""; } // "do we have it?", not an amount
    SH.draft.ingredients.push(g);
    commitIng();
    inp.value = "";
    amtShow(c.querySelector("[data-amt]"), "");
    markDirty();
    paintIngredients();
    inp.focus();
  }
  // A recipe's ingredient list, pasted as it came (a website, a message): one
  // a line. Links, times ("30 mins") and section headings ("Sauce", a line of
  // a word or two right before an amount) aren't ingredients; a repeat (the
  // garlic in the chicken AND the sauce) is added once. Spoons of things and
  // long-life things come in as "usually have". The original goes in the notes
  // if they're empty — the amounts are what you cook with.
  function pasteIngredients(text) {
    var lines = String(text || "").split("\n").map(function (l) { return l.trim(); }), have = {}, d = SH.draft;
    d.ingredients.forEach(function (g) { have[key(g.name)] = 1; });
    // a recipe as she sends it starts with its name, then the link
    var real = lines.filter(Boolean), nameIn = SE.body.querySelector('[data-f="name"]');
    if (real.length > 1 && /^https?:\/\//i.test(real[1]) && !/[\d,]/.test(real[0]) && real[0].split(/\s+/).length <= 6) {
      if (nameIn && !clean(nameIn.value)) nameIn.value = cap(clean(real[0])).slice(0, 80);
      lines[lines.indexOf(real[0])] = "";
    }
    lines.forEach(function (line, i) {
      if (!line || /^https?:\/\//i.test(line) || /^\d+\s*(?:mins?|minutes|hrs?|hours)\b/i.test(line) || /:$/.test(line) ||
          /^(?:ingredients|method|instructions|directions|notes?|to serve|for the \w+)$/i.test(line)) return;
      var next = "";
      for (var j = i + 1; j < lines.length && !next; j++) next = lines[j];
      if (!/\d/.test(line) && !/,/.test(line) && line.split(/\s+/).length <= 2 && /^[\d½¼¾⅓⅔⅛]/.test(next)) return; // a heading
      var g = parse(line, true);
      if (!g || have[key(g.name)]) return;
      have[key(g.name)] = 1;
      var skip = g.kitchen || longLife(g.name), ing = { name: g.name, qty: skip ? "" : g.qty, cat: categorise(g.name) };
      if (skip) ing.skip = true;
      d.ingredients.push(ing);
    });
    var note = SE.body.querySelector('[data-f="note"]');
    if (note && !clean(note.value)) note.value = cleanNote(text);
  }
  function saveRecipeSheet() {
    commitIng();
    var d = SH.draft, name = clean(SE.body.querySelector('[data-f="name"]').value);
    if (!name) { sheetErr("Give it a name."); SE.body.querySelector('[data-f="name"]').focus(); return; }
    var pending = clean(SE.body.querySelector("[data-ing-name]").value);
    if (pending) addIngredient(); // typed but not added yet — that's still meant
    if (!d.ingredients.length) { sheetErr("Add at least one ingredient."); SE.body.querySelector("[data-ing-name]").focus(); return; }
    var rec = { id: d.id, name: cap(name), icon: d.icon, note: cleanNote(SE.body.querySelector('[data-f="note"]').value),
      ingredients: d.ingredients.map(function (g) {
        var o = { name: g.name, qty: g.qty || "", cat: g.cat || categorise(g.name) };
        if (g.skip) o.skip = true;
        return o;
      }) };
    if (d.used) rec.used = d.used;
    var isNew = SH.isNew;
    saveRecipe(rec);
    closeSheet(true);
    say(isNew ? "Added " + rec.name + " to your recipes — tap it to shop for it" : "Saved " + rec.name);
  }

  // ── the toast (one at a time, with Undo when there is something to undo) ─
  var toast = null, toastT = null, undoFn = null;
  function say(msg, o) {
    o = o || {};
    if (!toast) {
      toast = document.createElement("div");
      toast.className = "sh-toast";
      toast.setAttribute("role", "status");
      document.body.appendChild(toast); // not in a card: a backdrop-filter there would trap position:fixed
      toast.addEventListener("click", function (e) {
        if (e.target.closest("[data-sh-undo]") && undoFn) { var f = undoFn; undoFn = null; f(); hide(); }
      });
    }
    undoFn = o.undo || null;
    toast.className = "sh-toast" + (o.bad ? " bad" : "");
    toast.innerHTML = '<span>' + esc(msg) + '</span>' + (undoFn ? '<button type="button" data-sh-undo>Undo</button>' : '');
    placeToast();
    toast.classList.add("show");
    clearTimeout(toastT);
    toastT = setTimeout(hide, undoFn ? 6500 : o.bad ? 6000 : 3000);
  }
  function hide() { clearTimeout(toastT); if (toast) toast.classList.remove("show"); undoFn = null; }
  // Above Glance's phone bar when it's showing — measured from the bar's TOP
  // edge: the .mobile-navigation box also holds its ☰ drawer, parked below the
  // screen, so its height is ~600px, not the bar's 50. While a sheet is open
  // the toast sits at the top instead, clear of the sheet's buttons — and
  // openSheet/closeSheet call this too, so one already showing moves with it.
  function placeToast() {
    if (!toast) return;
    var nav = document.querySelector(".mobile-navigation"), lift = 0;
    if (nav && getComputedStyle(nav).display !== "none") lift = Math.max(0, window.innerHeight - nav.getBoundingClientRect().top);
    toast.classList.toggle("top", !!SH);
    toast.style.bottom = SH ? "" : Math.round(lift + 14) + "px";
  }

  // ── input ────────────────────────────────────────────────────────────────
  function buzz() { try { if (navigator.vibrate) navigator.vibrate(8); } catch (_) {} }
  // An open − / + on a row folds back into its pill after a few quiet
  // seconds, or at the first tap anywhere else.
  function stepFor(id) {
    clearTimeout(ui.stepT);
    ui.step = id;
    ui.stepT = id ? setTimeout(function () { ui.step = null; refresh(); }, 4000) : null;
    refresh();
  }
  function remember(k, v) { try { localStorage.setItem(k, v); } catch (_) {} }

  function onClick(e) {
    var t = e.target;
    if (!t.closest) return;
    if (SE && SE.root.contains(t)) { onSheetClick(t); return; }
    if (ui.step && !t.closest(".sh-stepper")) stepFor(null);
    var tab = t.closest("[data-sh-tab]");
    if (tab) { setTab(tab.getAttribute("data-sh-tab")); return; }
    // The panes live inside the list card: route them before the list.
    if (t.closest("#sh-usuals")) { onUsualClick(t); return; }
    if (t.closest("#sh-recipes")) { onRecipeClick(t); return; }
    if (t.closest("#sh-list")) onListClick(t);
  }

  function onListClick(t) {
    var el, row = t.closest("[data-id]"), id = row && row.getAttribute("data-id");
    if (t.closest("[data-sh-addx]")) {
      if ((el = t.closest("[data-amt-step]"))) { amtStep(el); ui.addTouched = true; }
      else if ((el = t.closest("[data-amt-unit]"))) { amtUnit(el); ui.addTouched = true; }
      else if ((el = t.closest("[data-add-cat]"))) { ui.addCat = el.getAttribute("data-add-cat"); addSync(); buzz(); }
      return;
    }
    if ((el = t.closest("[data-part-void]")) && id) {
      voidPart(id, el.getAttribute("data-part-void"));
      buzz();
      refresh();
      return;
    }
    if (t.closest("[data-flag-all]") && id) {
      var fa = byId(current(), id);
      if (fa) { edit(id, { settled: true }); ui.open = null; say(fa.name + ": getting " + (fa.qty || "both")); }
      return;
    }
    if (t.closest("[data-flag-one]") && id) {
      var fo = byId(current(), id), one = fo && justOne(fo);
      if (fo) { edit(id, { qty: one, settled: true }); ui.open = null; say(fo.name + ": just " + (one || "one")); }
      return;
    }
    if (t.closest("[data-sh-open]") && id) {
      ui.open = ui.open === id ? null : id;
      refresh();
      return;
    }
    if (t.closest("[data-sh-step-open]") && id) {
      stepFor(id);
    } else if ((el = t.closest("[data-sh-step]")) && id) {
      var cur = byId(current(), id), nq = cur && stepQty(cur.qty, +el.getAttribute("data-sh-step"));
      if (nq) { edit(id, { qty: nq }); buzz(); }
      stepFor(id);
    } else if (t.closest("[data-sh-tick]") && id) {
      var it = byId(current(), id);
      if (it) { toggle(id, !it.done); if (!it.done) buzz(); }
    } else if (t.closest("[data-sh-edit]") && id) {
      openItem(id);
    } else if ((el = t.closest("[data-sh-quick]"))) {
      addItems([{ name: el.getAttribute("data-sh-quick"), qty: el.getAttribute("data-qty") || "" }]);
      if (L) { var parts = L.input.value.split(/[,;]/); parts.pop(); L.input.value = parts.length ? parts.join(",") + ", " : ""; ui.typed = L.input.value; addSync(); L.input.focus(); }
      buzz();
      refresh();
    } else if (t.closest("[data-sh-got]")) {
      ui.got = !ui.got;
      remember("sh-got", ui.got ? "open" : "closed");
      refresh();
    } else if (t.closest("[data-sh-clear]")) {
      clear("done");
    } else if (t.closest("[data-sh-aisles]")) {
      openAisles();
    } else if ((el = t.closest("[data-sh-sort]"))) {
      openAisleSort(el.getAttribute("data-sh-sort"));
    } else if (t.closest("[data-sh-clearall]")) {
      if (Date.now() - ui.clearArm < 3000) { ui.clearArm = 0; clear("all"); }
      else { ui.clearArm = Date.now(); setTimeout(refresh, 3050); }
      refresh();
    }
  }

  function onUsualClick(t) {
    var el, s = current();
    if ((el = t.closest("[data-u-filter]"))) {
      ui.uGroup = el.getAttribute("data-u-filter");
      remember("sh-usual-group", ui.uGroup);
      refresh();
    } else if (t.closest("[data-u-edit]")) {
      ui.uEdit = !ui.uEdit;
      refresh();
    } else if ((el = t.closest("[data-u-want]"))) {
      openWant(el.getAttribute("data-u-want"));
    } else if ((el = t.closest("[data-u-open]"))) {
      openUsual(el.getAttribute("data-u-open"));
    } else if ((el = t.closest("[data-g-open]"))) {
      openGroup(el.getAttribute("data-g-open"));
    } else if ((el = t.closest("[data-u-sort]"))) {
      openPantrySort(el.getAttribute("data-u-sort"));
    } else if (t.closest("[data-g-new]")) {
      openGroup(null);
    } else if (t.closest("[data-u-new]")) {
      openUsual(null, ui.uGroup !== "all" && ui.uGroup !== "none" ? ui.uGroup : "");
    }
  }

  function onRecipeClick(t) {
    var el;
    if ((el = t.closest("[data-r-open]"))) {
      openCook(el.getAttribute("data-r-open"));
    } else if (t.closest("[data-r-new]")) {
      openRecipeEditor(null);
    }
  }

  function onSheetClick(t) {
    var el, b = SE.body;
    if (t === SE.root) { closeSheet(); return; } // the scrim, outside the sheet
    if (t.closest("[data-sheet-close]")) { closeSheet(); return; }
    if ((el = t.closest("[data-amt-step]"))) { amtStep(el); return; }
    if ((el = t.closest("[data-amt-unit]"))) { amtUnit(el); return; }
    if ((el = t.closest("[data-pick-cat]"))) {
      SH.cat = el.getAttribute("data-pick-cat");
      el.parentNode.querySelectorAll("[data-pick-cat]").forEach(function (x) {
        var on = x === el; x.classList.toggle("on", on); x.setAttribute("aria-pressed", String(on));
      });
      markDirty();
      return;
    }
    var it, s = current();
    switch (SH.kind) {
      case "aisles":
        if ((el = t.closest("[data-mv-up]"))) moveRow(+el.getAttribute("data-mv-up"), -1);
        else if ((el = t.closest("[data-mv-down]"))) moveRow(+el.getAttribute("data-mv-down"), 1);
        else if ((el = t.closest("[data-shop]"))) { pickShop(el.getAttribute("data-shop")); buzz(); }
        else if (t.closest("[data-shop-new]")) { var nd = newShop(SH.order); markDirty(); pickShop(nd.id); }
        else if ((el = t.closest("[data-shop-del]"))) { if (armed(el, "Tap again to delete")) deleteShop(); }
        else if (t.closest("[data-aisle-save]")) saveAisles();
        return;
      case "order":
        if ((el = t.closest("[data-mv-up]"))) moveRow(+el.getAttribute("data-mv-up"), -1);
        else if ((el = t.closest("[data-mv-down]"))) moveRow(+el.getAttribute("data-mv-down"), 1);
        else if (t.closest("[data-order-save]")) {
          var save = SH.save, order = SH.order.slice(), dirty = SH.dirty;
          closeSheet(true);
          if (dirty) save(order);
        }
        return;
      case "item":
        if ((el = t.closest("[data-part-void]"))) {
          voidPart(SH.id, el.getAttribute("data-part-void"));
          buzz();
          var now2 = byId(current(), SH.id), box = b.querySelector("[data-item-parts]");
          if (now2 && box) {
            if ((now2.parts || []).length >= 2) box.innerHTML = partsHtml(now2);
            else box.closest(".sh-field").remove();
            if (!SH.dirty) amtShow(b.querySelector("[data-amt]"), now2.qty || "");
          }
          return;
        }
        if (t.closest("[data-item-save]")) saveItem();
        else if ((el = t.closest("[data-item-del]"))) {
          var gone = SH.id;
          closeSheet(true);
          remove([gone]);
        } else if ((el = t.closest("[data-item-usual]"))) {
          it = byId(s, SH.id);
          if (!it) return;
          var name = clean(b.querySelector('[data-f="name"]').value) || it.name, was = usualOf(s, name);
          if (was) { deleteUsual(was); el.textContent = "☆ Add to pantry"; el.setAttribute("aria-pressed", "false"); }
          else {
            saveUsual({ id: rid(), name: cap(name), qty: amtRead(b.querySelector("[data-amt]")), cat: SH.cat, icon: "", group: "" });
            el.textContent = "★ In the pantry"; el.setAttribute("aria-pressed", "true");
            say(cap(name) + " is in the pantry now");
          }
        }
        return;
      case "want":
        var wx = usual(s, SH.id);
        if (!wx) { closeSheet(true); return; }
        if (t.closest("[data-want-add]")) {
          var wq = amtRead(b.querySelector("[data-amt]"));
          closeSheet(true);
          addUsual(wx, wq);
        } else if (t.closest("[data-want-edit]")) {
          closeSheet(true);
          openUsual(wx.id);
        }
        return;
      case "usual":
        if (t.closest("[data-u-save]")) saveUsualSheet();
        else if ((el = t.closest("[data-u-del]"))) {
          var u = usual(s, SH.id);
          if (u && armed(el, "Tap again to delete")) { closeSheet(true); deleteUsual(u); }
        } else if (t.closest("[data-u-pic]")) {
          var grid = b.querySelector("[data-u-pics]");
          grid.hidden = !grid.hidden;
          b.querySelector("[data-u-pic]").setAttribute("aria-expanded", String(!grid.hidden));
        } else if ((el = t.closest("[data-u-seticon]"))) {
          SH.draft.icon = el.getAttribute("data-u-seticon");
          b.querySelector("[data-u-pic]").innerHTML = pic(iconFor({ name: clean(b.querySelector('[data-f="name"]').value), cat: SH.cat, icon: SH.draft.icon }));
          el.parentNode.querySelectorAll("button").forEach(function (x) { x.classList.toggle("on", x === el); });
          el.parentNode.hidden = true;
          markDirty();
        } else if ((el = t.closest("[data-u-group]"))) {
          SH.draft.group = el.getAttribute("data-u-group");
          el.parentNode.querySelectorAll("[data-u-group]").forEach(function (x) {
            var on = x === el; x.classList.toggle("on", on); x.setAttribute("aria-pressed", String(on));
          });
          markDirty();
        } else if (t.closest("[data-g-inline]")) {
          var row = b.querySelector("[data-g-row]");
          row.hidden = false;
          row.querySelector("input").focus();
        } else if (t.closest("[data-g-make]")) {
          makeGroupInline();
        }
        return;
      case "group":
        if (t.closest("[data-g-save]")) {
          var gname = clean(b.querySelector('[data-f="name"]').value);
          if (!gname) { sheetErr("Give the group a name."); return; }
          var isNew = SH.isNew, gid = SH.id;
          saveGroup({ id: gid, name: gname });
          closeSheet(true);
          if (isNew) { ui.uGroup = gid; remember("sh-usual-group", gid); say("Made the " + gname + " group — add things to it"); }
        } else if ((el = t.closest("[data-g-del]"))) {
          var g = group(s, SH.id);
          if (g && armed(el, "Tap again to delete")) { closeSheet(true); deleteGroup(g); }
        }
        return;
      case "cook":
        var r = recipe(s, SH.id);
        if (!r) { closeSheet(true); return; }
        if ((el = t.closest("[data-cook-ing]"))) {
          var i = +el.getAttribute("data-cook-ing");
          if (SH.off[i]) delete SH.off[i]; else SH.off[i] = true;
          refresh();
        } else if (t.closest("[data-cook-all]")) {
          var allOn = mainOn(r);
          r.ingredients.forEach(function (g, j) { if (!g.skip) { if (allOn) SH.off[j] = true; else delete SH.off[j]; } });
          refresh();
        } else if (t.closest("[data-have-edit]")) {
          haveStart(r);
        } else if ((el = t.closest("[data-have-flip]"))) {
          var hi = +el.getAttribute("data-have-flip");
          if (SH.have) {
            if (SH.have[hi]) delete SH.have[hi]; else SH.have[hi] = true;
            SH.dirty = haveChanged(r);
            refresh();
            buzz();
          }
        } else if (t.closest("[data-have-cancel]")) {
          haveEnd();
        } else if (t.closest("[data-have-save]")) {
          haveSave(r);
        } else if (t.closest("[data-cook-edit]")) {
          closeSheet(true);
          openRecipeEditor(r.id);
        } else if (t.closest("[data-cook-add]")) {
          var pick = r.ingredients.filter(function (g, j) { return !SH.off[j]; });
          if (!pick.length) return;
          var res = addItems(pick.map(function (g) { return { name: cap(g.name), qty: g.qty, cat: g.cat && g.cat !== "other" ? g.cat : undefined }; }),
            { from: r.name, recipe: r.id });
          closeSheet(true);
          say("Added " + plural(pick.length, "thing", "things") + " for " + r.name +
            (res.dup.length ? " · " + res.dup.length + " already on the list — ⚑ to check" : ""),
            { undo: function () { uncook(res, r.name); } });
          buzz();
        }
        return;
      case "recipe":
        if (t.closest("[data-r-save]")) saveRecipeSheet();
        else if ((el = t.closest("[data-r-del]"))) {
          var rr = recipe(s, SH.id);
          if (rr && armed(el, "Tap again to delete")) { closeSheet(true); deleteRecipe(rr); }
        } else if (t.closest("[data-r-pic]")) {
          var pg = b.querySelector("[data-r-pics]");
          pg.hidden = !pg.hidden;
          b.querySelector("[data-r-pic]").setAttribute("aria-expanded", String(!pg.hidden));
        } else if ((el = t.closest("[data-r-seticon]"))) {
          SH.draft.icon = el.getAttribute("data-r-seticon");
          b.querySelector("[data-r-pic]").textContent = SH.draft.icon;
          el.parentNode.querySelectorAll("button").forEach(function (x) { x.classList.toggle("on", x === el); });
          el.parentNode.hidden = true;
          markDirty();
        } else if (t.closest("[data-ing-add]")) {
          addIngredient();
        } else if ((el = t.closest("[data-ing-skip]"))) {
          commitIng();
          var sg = SH.draft.ingredients[+el.getAttribute("data-ing-skip")];
          if (sg) { if (sg.skip) delete sg.skip; else sg.skip = true; }
          markDirty();
          paintIngredients();
        } else if ((el = t.closest("[data-ing-edit]"))) {
          commitIng();
          SH.ingEdit = +el.getAttribute("data-ing-edit");
          paintIngredients(SH.ingEdit);
        } else if (t.closest("[data-ing-done]")) {
          commitIng();
          markDirty();
          paintIngredients();
        } else if ((el = t.closest("[data-ing-del]"))) {
          commitIng();
          SH.draft.ingredients.splice(+el.getAttribute("data-ing-del"), 1);
          markDirty();
          paintIngredients();
        } else if (t.closest("[data-ing-paste]")) {
          var pb = b.querySelector("[data-ing-pastebox]");
          pb.hidden = !pb.hidden;
          if (!pb.hidden) pb.querySelector("textarea").focus();
        } else if (t.closest("[data-ing-paste-go]")) {
          var ta = b.querySelector("[data-ing-pastebox] textarea");
          pasteIngredients(ta.value);
          ta.value = "";
          b.querySelector("[data-ing-pastebox]").hidden = true;
          markDirty();
          paintIngredients();
        }
        return;
    }
  }
  // "+ New group" from inside a usual's sheet: make it and pick it.
  function makeGroupInline() {
    var row = SE.body.querySelector("[data-g-row]"), name = clean(row.querySelector("input").value);
    if (!name) { row.querySelector("input").focus(); return; }
    var s = current(), had = s.groups.filter(function (g) { return g.name.toLowerCase() === name.toLowerCase(); })[0];
    var g = had || { id: rid(), name: name };
    if (!had) saveGroup(g);
    SH.draft.group = g.id;
    row.querySelector("input").value = "";
    row.hidden = true;
    // drawn from the optimistic state, which already has the new group
    SE.body.querySelector("[data-u-groups]").innerHTML = groupChips(current(), g.id);
    markDirty();
  }

  function onKey(e) {
    var t = e.target;
    if (!t.closest) return;
    var tab = t.closest("[data-sh-tab]");
    if (tab && (e.key === "ArrowLeft" || e.key === "ArrowRight" || e.key === "Home" || e.key === "End")) {
      e.preventDefault();
      var i = TAB_IX[ui.tab], n = TABS.length;
      i = e.key === "Home" ? 0 : e.key === "End" ? n - 1 : (i + (e.key === "ArrowRight" ? 1 : n - 1)) % n;
      setTab(TABS[i][0]);
      var b = L && L.root.querySelector('[data-sh-tab="' + TABS[i][0] + '"]');
      if (b) b.focus();
      return;
    }
    if (e.key === "Enter" && L && t.closest("[data-sh-addx]")) { e.preventDefault(); L.form.requestSubmit(); return; }
    if (SH && SE.root.contains(t)) {
      if (e.key === "Escape") { e.preventDefault(); closeSheet(); return; }
      if (e.key !== "Enter" || t.tagName === "TEXTAREA") return;
      e.preventDefault();
      if (t.closest("[data-ing-compose]")) addIngredient();
      else if (t.closest(".shx-ed")) { commitIng(); markDirty(); paintIngredients(); }
      else if (t.closest("[data-g-row]")) makeGroupInline();
      else if (SH.kind === "recipe" && t.matches('[data-f="name"]')) SE.body.querySelector("[data-ing-name]").focus();
      else { var go = SE.foot.querySelector(".sh-btn.go:not(:disabled)"); if (go) go.click(); }
      return;
    }
    if (e.key === "Escape" && L && t === L.input) { L.input.value = ""; ui.typed = ""; refresh(); }
  }
  function onInput(e) {
    var t = e.target;
    if (t.closest && t.closest("[data-sh-addx]")) { ui.addTouched = true; return; }
    if (!SH || !SE || !SE.root.contains(t)) return;
    markDirty();
    if (SH.kind === "aisles" && t.matches("[data-shop-name]") && SH.drafts[SH.sel]) {
      SH.drafts[SH.sel].name = t.value;
      var c = SE.body.querySelector('[data-shop="' + SH.sel + '"]');
      if (c && c.firstChild) c.firstChild.nodeValue = clean(t.value) || "New shop";
      saveLabel();
    }
    // A usual's picture follows its name until one is picked.
    if (SH.kind === "usual" && t.matches('[data-f="name"]') && !SH.draft.icon) {
      SE.body.querySelector("[data-u-pic]").innerHTML = pic(iconFor({ name: t.value || "?", cat: SH.cat }));
    }
  }

  // ── go ───────────────────────────────────────────────────────────────────
  function render() {
    queued = false;
    var s = current();
    if (!s) return;
    ranks(s);
    drawList(s); // first: it builds the card the tabs and the trolley bar live in
    drawTabs(s);
    drawProg(s);
    drawUsuals(s);
    drawRecipes(s);
    paintSheet(s);
  }
  function refresh() { if (!queued) { queued = true; requestAnimationFrame(render); } }

  D.ready("#sh-list", function () {
    D.stream(API + "/events", { state: function (s) { take(s); kick(); } }, "sh-live");
    document.addEventListener("click", onClick);
    document.addEventListener("keydown", onKey);
    document.addEventListener("input", onInput);
    // rAF doesn't run in a hidden tab; draw what came in while it was hidden.
    document.addEventListener("visibilitychange", function () { if (!document.hidden) render(); });
  });
})();
