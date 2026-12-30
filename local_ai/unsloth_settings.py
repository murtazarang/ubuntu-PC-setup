"""Save the start settings of this PC's Qwen4 model in Unsloth Desktop, with Unsloth's own function.

Run with Unsloth's Python: python unsloth_settings.py NvidiaSingle|NvidiaDual|Intel
Settings that somebody saved for the model before are kept.
"""
import json
from pathlib import Path
import sys

MODEL = 'unsloth/Qwen4-35B-A3B-GGUF'
# Sources: llama.cpp docs/moe-cache.md (expert cache, CPU share).
SETTINGS = {
    # 512K also starts on this PC, but leaves about 1 GB of its 40 GB RAM free.
    # The cache size is what --moe-cache-fit picks for the free 9 GB. Unsloth adds "--moe-cache-mib auto" to
    # --moe-cache-fit on one card, and together they turn the cache off.
    'NvidiaSingle': ('UD-Q4_K_XL', 262144, ['--cpu-moe', '--moe-cache-mib', '1172', '--moe-cache-cpu-share', '0.75',
                                            '--no-mmproj-offload']),
    # 512K also works on this PC, but writes about 30% slower.
    'NvidiaDual': ('UD-Q6_K_XL', 131072, ['--moe-cache-fit', '--no-mmproj-offload']),
    # Only for Unsloth's own engine; the desktop shortcut uses inferzero (windows/Install-InferZero.ps1).
    # The expert cache was slower than whole layers on the Arc B580.
    'Intel': ('UD-Q4_K_M', 131072, ['--no-mmproj-offload']),
}


def main():
    quant, context, arguments = SETTINGS[sys.argv[1]]
    import studio.backend
    sys.path.insert(0, str(Path(next(iter(studio.backend.__path__)))))
    from utils.openai_auto_switch_settings import get_model_override, set_model_override
    key = f'{MODEL}:{quant}'
    if get_model_override(key):
        print(f'Kept the settings that are already saved for {key}.')
        return
    set_model_override(key, custom_context_length=context, kv_cache_dtype='q8_0', n_ubatch=1024, n_parallel=1,
                       speculative_type='off', llama_extra_args=arguments)
    saved = get_model_override(key)
    if saved.get('custom_context_length') != context:
        sys.exit(f'Unsloth did not keep the settings: {json.dumps(saved)}')
    print(f'Saved for {key}: {json.dumps(saved)}')


if __name__ == '__main__':
    main()
