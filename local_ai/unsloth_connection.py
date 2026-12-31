"""Connect Unsloth Desktop to the local Qwen4 server, with Unsloth's own functions.

Run with Unsloth's Python: python unsloth_connection.py MODEL [LONGEST_ANSWER]
LONGEST_ANSWER is the limit in tokens of one answer with its thinking, not the context size. Unsloth reads it from
Strata, but not from Basalt-Ampere. It then uses 8192, too few for a whole web page ("reached the Max Tokens limit").
"""
from pathlib import Path
import sys
from urllib.parse import quote
import uuid

BASE_URL = 'http://127.0.0.1:8090/v1'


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
    if len(sys.argv) > 2:
        longest = int(sys.argv[2])
        key = f"external::{provider}::{quote(models[0], safe='')}"
        saved = (studio_db.list_chat_settings().get('inferenceParamsByModel') or {}).get(key) or {}
        if (saved.get('maxTokens') or 0) < longest:
            studio_db.upsert_chat_settings_merge({'inferenceParamsByModel': {key: {'maxTokens': longest}}})
    print(f'Unsloth is connected to {models[0]}.')


if __name__ == '__main__':
    main()
