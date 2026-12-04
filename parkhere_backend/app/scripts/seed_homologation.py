"""Entry point for rebuilding the homologation catalogue.

Kept separate from the generic demo entry point so deployment scripts can
select the intended dataset without importing implementation details.
"""

import asyncio

from app.scripts.seed_mvp_data import seed_homologation_valenca


if __name__ == "__main__":
    asyncio.run(seed_homologation_valenca())
