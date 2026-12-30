"""Add the local inferzero server to Unsloth Desktop as a connection, with Unsloth's own function."""
from pathlib import Path
import sys
import uuid

BASE_URL = 'http://127.0.0.1:8090/v1'
MODELS = ['qwen4-35b-a3b']


def main():
    import studio.backend
    sys.path.insert(0, str(Path(next(iter(studio.backend.__path__)))))
    from storage import providers_db
    if any(row['base_url'] == BASE_URL for row in providers_db.list_providers()):
        print('The connection already exists.')
        return
    providers_db.create_provider(id=uuid.uuid4().hex[:16], provider_type='llama_cpp', display_name='Qwen4 on this PC',
                                 base_url=BASE_URL, models=MODELS, available_models=MODELS)
    print('Added the connection:', [(row['display_name'], row['base_url'], row['models']) for row in providers_db.list_providers()])


if __name__ == '__main__':
    main()
