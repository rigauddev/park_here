"""Entry point for the complete ServiceHub demo dataset."""

import asyncio

from app.scripts.seed_mvp_data import seed


if __name__ == "__main__":
    asyncio.run(seed())
