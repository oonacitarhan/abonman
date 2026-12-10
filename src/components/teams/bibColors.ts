export interface BibColorPreset {
  name: string;
  hex: string;
  ring: string;
}

/**
 * Classic Turkish halı saha bib / yelek colors with high-contrast outlines
 * tailored for Night Floodlight turf visibility.
 */
export const BIB_COLOR_PRESETS: readonly BibColorPreset[] = [
  { name: "Beyaz", hex: "#F2F6F3", ring: "#C4D1C8" },
  { name: "Siyah", hex: "#1C2420", ring: "#5E7468" },
  { name: "Yeşil", hex: "#1E8E4E", ring: "#5AE095" },
  { name: "Turuncu", hex: "#EA580C", ring: "#FB923C" },
  { name: "Kırmızı", hex: "#DC2626", ring: "#F87171" },
  { name: "Mavi", hex: "#2563EB", ring: "#60A5FA" },
  { name: "Sarı", hex: "#EAB308", ring: "#FDE047" },
] as const;

function parseHexRgb(hex: string): [number, number, number] | null {
  const clean = hex.trim().replace(/^#/, "");
  if (!/^[0-9a-fA-F]{6}$/.test(clean)) return null;
  const r = parseInt(clean.slice(0, 2), 16);
  const g = parseInt(clean.slice(2, 4), 16);
  const b = parseInt(clean.slice(4, 6), 16);
  return [r, g, b];
}

/**
 * Returns WCAG-safe high-contrast ink color (`#0B0F0D` or `#F6FAF7`)
 * for jersey numbers and initials rendered on top of any bib color.
 */
export function getContrastInk(hex: string): string {
  const rgb = parseHexRgb(hex);
  if (!rgb) return "#F6FAF7";
  const [r, g, b] = rgb.map((v) => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
  }) as [number, number, number];
  const luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  return luminance > 0.42 ? "#0B0F0D" : "#F6FAF7";
}

/**
 * Returns an outline ring color ensuring dark bibs stay visible on dark turf
 * and bright bibs stay sharply defined.
 */
export function getBibRingColor(hex: string): string {
  const preset = BIB_COLOR_PRESETS.find(
    (p) => p.hex.toLowerCase() === hex.trim().toLowerCase()
  );
  if (preset) return preset.ring;

  const ink = getContrastInk(hex);
  return ink === "#0B0F0D" ? "rgba(11, 15, 13, 0.35)" : "rgba(242, 246, 243, 0.45)";
}

/**
 * Produces a concise readable pitch nameplate (first name + last initial if multi-word)
 * so labels remain legible without overlapping neighbors on mobile screens.
 */
export function formatPitchShortName(displayName: string): string {
  const clean = displayName.trim();
  if (!clean) return "Oyuncu";
  const parts = clean.split(/\s+/).filter(Boolean);
  if (parts.length === 1) {
    return parts[0]!.length > 11 ? `${parts[0]!.slice(0, 10)}.` : parts[0]!;
  }
  const first = parts[0]!;
  const lastInitial = parts[parts.length - 1]![0] ?? "";
  if (first.length <= 8) {
    return `${first} ${lastInitial}.`;
  }
  return `${first.slice(0, 8)}. ${lastInitial}.`;
}
