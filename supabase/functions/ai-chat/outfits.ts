type Garment = {
  id: string | number;
  main_category: string;
  image_path?: string;
  background_removed_image_path?: string;
  display_name?: string;
  subcategory?: string;
  main_color?: string;
  style_tags?: string[];
  season?: string[];
};

const preferences: Record<string, RegExp> = {
  work: /셔츠|슬랙스|로퍼|블레이저|포멀|formal|oxford|slacks|loafer|blazer/i,
  school: /데님|청바지|맨투맨|후드|스니커|denim|jean|sneaker|hood/i,
  date: /니트|가디건|스커트|원피스|knit|cardigan|skirt|dress/i,
  walk: /조거|운동화|티셔츠|스포츠|jogger|sneaker|t-shirt|sport/i,
  clean: /미니멀|무지|셔츠|슬랙스|단정|minimal|plain|slacks|classic/i,
  relaxed: /캐주얼|와이드|루즈|후드|편한|casual|wide|loose|hood/i,
  bold: /포인트|패턴|스트릿|프린트|pattern|street|print|graphic/i,
};

export function validChoice(occasion: unknown, style: unknown) {
  return typeof occasion === "string" && ["work", "school", "date", "walk", "auto"].includes(occasion)
    && typeof style === "string" && ["clean", "relaxed", "bold", "auto"].includes(style);
}

function neutral(color = "") {
  const hex = /^#?([0-9a-f]{6})$/i.exec(color);
  if (!hex) return /black|white|gr[ae]y|navy|beige|검정|블랙|흰색|화이트|회색|네이비|베이지/i.test(color);
  const channels = [0, 2, 4].map(i => parseInt(hex[1].slice(i, i + 2), 16));
  return Math.max(...channels) - Math.min(...channels) < 38;
}

export type ClipMatch = { clothing_id: string; category: string; similarity: number };

const itemTerms: Record<string, RegExp> = {
  top: /상의|셔츠|니트|블라우스|후드|shirt|knit|blouse|hoodie/i,
  bottom: /하의|팬츠|슬랙스|바지|스커트|데님|pants|slacks|jeans|skirt|trousers/i,
  shoes: /신발|스니커즈|로퍼|운동화|부츠|shoes|sneakers|loafers|boots/i,
  dress: /원피스|드레스|dress/i,
  outer: /아우터|재킷|자켓|코트|가디건|jacket|coat|blazer|cardigan/i,
};

export function suggestedSlot(category: string, answer: string) {
  return Object.hasOwn(itemTerms, category) && itemTerms[category].test(answer);
}

export function promptLabel(text: string) {
  const occasion = /출근|면접|회사|office|interview|workwear/i.test(text) ? "work"
    : /학교|등교|캠퍼스|school|campus/i.test(text) ? "school"
    : /데이트|date night/i.test(text) ? "date"
    : /산책|외출|walk/i.test(text) ? "walk" : "auto";
  const style = /깔끔|미니멀|단정|minimal|polished/i.test(text) ? "clean"
    : /편안|편하게|캐주얼|relaxed|casual/i.test(text) ? "relaxed"
    : /포인트|화려|bold/i.test(text) ? "bold" : "auto";
  return occasion + "." + style;
}

export function rankOutfits(rows: Garment[], occasion: string, style: string, matches: ClipMatch[] = [], weather = "") {
  const scores = new Map(matches.map(match => [match.clothing_id, match.similarity]));
  const slots = ["top", "bottom", "dress", "shoes", "outer"];
  const month = new Date().getUTCMonth();
  const season = ["winter", "spring", "summer", "fall"][Math.floor(((month + 1) % 12) / 3)];
  const ranked = rows.filter(row => slots.includes(row.main_category)).map(row => {
    const labels = [row.display_name, row.subcategory, ...(row.style_tags ?? [])].join(" ");
    const basic = neutral(row.main_color ?? "");
    // A .05 cosine difference contributes one point. Unindexed items retain their rule score.
    const similarity = scores.get(String(row.id));
    const visual = similarity == null ? 0 : Math.max(-2, Math.min(2, (similarity - 0.23) * 20));
    const weatherScore = weather === "cold" ? (row.season?.includes("winter") ? 4 : 0) + (/패딩|울코트|플리스|puffer|wool|fleece/i.test(labels) ? 5 : 0)
      : weather === "hot" ? (row.season?.includes("summer") ? 4 : 0)
      : weather === "rain" ? (/방수|레인|워터프루프|waterproof|raincoat/i.test(labels) ? 6 : 0) : 0;
    const score = weatherScore + visual + (preferences[occasion]?.test(labels) ? 4 : 0)
      + (preferences[style]?.test(labels) ? 3 : 0)
      + (row.season?.includes(season) ? 2 : 0)
      + (style === "clean" && basic ? 2 : 0)
      + (style === "bold" && row.main_color && !basic ? 2 : 0);
    return { row, basic, score };
  }).sort((a, b) => b.score - a.score);
  const groups = slots.map(slot => ranked.filter(item => {
    if (item.row.main_category !== slot) return false;
    if (slot !== "outer") return true;
    if (weather === "cold") return !item.row.season?.length || item.row.season.some(s => s !== "summer");
    return item.row.season?.length ? item.row.season.includes(season) : season !== "summer";
  }));
  // Keep a single accent colour in the initial outfit when neutral alternatives exist.
  let accent = false;
  for (const group of groups) {
    if (group === groups[2]) continue;
    if (accent) group.sort((a, b) => Number(b.basic) - Number(a.basic));
    if (group.length && !group[0].basic) accent = true;
  }
  return groups.flatMap(group => group.map(({ row }) => ({
    id: row.id,
    main_category: row.main_category,
    display_name: row.display_name || row.subcategory || row.main_category,
    main_color: row.main_color,
    image_path: row.image_path,
    background_removed_image_path: row.background_removed_image_path,
  })));
}
