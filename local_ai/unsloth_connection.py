"""Connect Unsloth Desktop to the local Qwen4 server, with Unsloth's own functions.

Run with Unsloth's Python: python unsloth_connection.py MODEL
"""
from pathlib import Path
import sys
import uuid

BASE_URL = 'http://127.0.0.1:8090/v1'


def main():
    models = [sys.argv[1]]
    import studio.backend
    sys.path.insert(0, str(Path(next(iter(studio.backend.__path__)))))
    from storage import providers_db
    existing = [row for row in providers_db.list_providers() if row['base_url'] == BASE_URL]
    if existing:
        providers_db.update_provider(existing[0]['id'], models=models, available_models=models)
    else:
        providers_db.create_provider(id=uuid.uuid4().hex[:16], provider_type='llama_cpp', display_name='Qwen4 on this PC',
                                     base_url=BASE_URL, models=models, available_models=models)
    print(f'Unsloth is connected to {models[0]}.')


if __name__ == '__main__':
    main()
