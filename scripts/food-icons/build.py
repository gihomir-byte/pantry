"""재료 그림을 모두 다시 그려요:  python3 scripts/food-icons/build.py
그린 뒤에는 service-worker.js 의 CACHE_NAME 숫자를 올려요. 안 올리면 쓰던 사람에게 옛 그림이 보여요."""
import importlib, kit
for m in ('veg', 'fruit', 'meat', 'pantry', 'dish'):
    importlib.import_module(m)
print(len(kit.DRAWN), '개를 그렸어요')
