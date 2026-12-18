from pathlib import Path
from PIL import Image


def remove_light_pixels_and_crop(
    input_path: Path,
    output_path: Path,
    threshold: int = 240,
    padding: int = 6,
) -> None:
    img = Image.open(input_path).convert("RGBA")
    width, height = img.size
    pixels = img.load()

    for y in range(height):
        for x in range(width):
            r, g, b, a = pixels[x, y]
            if a > 0 and r >= threshold and g >= threshold and b >= threshold:
                pixels[x, y] = (255, 255, 255, 0)

    bbox = img.getbbox()
    if bbox is not None:
        left = max(0, bbox[0] - padding)
        top = max(0, bbox[1] - padding)
        right = min(width, bbox[2] + padding)
        bottom = min(height, bbox[3] + padding)
        img = img.crop((left, top, right, bottom))

    output_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(output_path, format="PNG")
    print(f"Guardado en: {output_path} | Tamaño final: {img.size}")


if __name__ == "__main__":
    project_dir = Path(__file__).resolve().parent
    src_file = project_dir / "assets" / "images" / "logo_sport_and_life.png"
    dst_file = project_dir / "assets" / "images" / "logo_sport_and_life.png"
    remove_light_pixels_and_crop(src_file, dst_file, threshold=240, padding=6)