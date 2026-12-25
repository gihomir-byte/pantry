"""재료 그림을 모두 다시 그려요:  python3 scripts/food-icons/build.py"""
import importlib, kit
for m in ('veg', 'fruit', 'meat', 'pantry', 'dish'):
    importlib.import_module(m)
print(len(kit.DRAWN), '개를 그렸어요')
