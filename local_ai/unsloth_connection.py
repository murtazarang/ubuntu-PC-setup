"""Connect Unsloth Desktop to the local Qwen4 server and allow long answers, with Unsloth's own functions.

Run with Unsloth's Python: python unsloth_connection.py MODEL
"""
from pathlib import Path
import sys
from urllib.parse import quote
import uuid

BASE_URL = 'http://127.0.0.1:8090/v1'
# The longest single answer, with its thinking. This is not the context size, which the engine sets.
# Unsloth's own value, 8192, ends in "reached the Max Tokens limit" when Qwen4 writes a whole web page.
MAX_ANSWER_TOKENS = 32768


def main():
    models = [sys.argv[1]]
    import studio.backend
    sys.path.insert(0, str(Path(next(iter(studio.backend.__path__)))))
    from storage import providers_db, studio_db
    existing = [row for row in providers_db.list_providers() if row['base_url'] == BASE_URL]
    provider = existing[0]['id'] if existing else uuid.uuid4().hex[:16]
    if existing:
        providers_db.update_provider(provider, models=models, available_models=models)
    else:
        providers_db.create_provider(id=provider, provider_type='llama_cpp', display_name='Qwen4 on this PC',
                                     base_url=BASE_URL, models=models, available_models=models)
    key = f"external::{provider}::{quote(models[0], safe='')}"
    saved = (studio_db.list_chat_settings().get('inferenceParamsByModel') or {}).get(key) or {}
    if (saved.get('maxTokens') or 0) < MAX_ANSWER_TOKENS:
        studio_db.upsert_chat_settings_merge({'inferenceParamsByModel': {key: {'maxTokens': MAX_ANSWER_TOKENS}}})
    print(f'Unsloth is connected to {models[0]}.')


if __name__ == '__main__':
    main()
