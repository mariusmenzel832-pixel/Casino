// Hier stehen alle deine Slots. Ein neuer Slot = ein neuer Block in dieser Liste
// plus eine Zeile in der Datenbank-Tabelle "slots" (gleiche id!).
// Die Reihenfolge der 7 Symbole muss zur Reihenfolge der Gewichte in der Datenbank passen.
const SLOTS = [
  {
    id: "fruit",
    name: "Fruit Slots",
    icon: "🎰",
    desc: "Der Klassiker",
    symbols: ["🍒", "🍋", "🍊", "🍇", "🔔", "⭐", "7️⃣"],
    accent: "#e8b64a", bg: "#0d3b2e", bgDark: "#082a21"
  },
  {
    id: "pharaoh",
    name: "Pharaoh Gold",
    icon: "🏺",
    desc: "Schätze im Wüstensand",
    symbols: ["🐪", "🐍", "🏺", "🪲", "👁️", "👑", "☀️"],
    accent: "#f0c14b", bg: "#4a2e12", bgDark: "#2a1807"
  },
  {
    id: "diamond",
    name: "Diamond Rush",
    icon: "💎",
    desc: "Selten, aber riesig",
    symbols: ["⚪", "🔵", "🟣", "💍", "🔮", "💠", "💎"],
    accent: "#6fd3ff", bg: "#10284a", bgDark: "#091830"
  },
  {
    id: "candy",
    name: "Candy Rush",
    icon: "🍭",
    desc: "7×7 Feld mit Multiplikatoren",
    href: "candy.html",
    accent: "#ff8fc8"
  }
];
