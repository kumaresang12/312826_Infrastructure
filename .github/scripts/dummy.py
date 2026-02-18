"""Dummy sanity script for testing CI/CD pipeline."""
import os
from typing import Final
import sys
import logging

AWS_REGION: Final[str] = os.getenv("AWS_REGION", "us-dummy-0815")

# Define the component name constant
COMPONENT_NAME: Final[str] = "dummy_component"

# Define the log file path (for simplicity, using a fixed name here)
LOG_FILE: Final[str] = "dummy.log"

file_handler = logging.FileHandler(LOG_FILE)
file_handler.setLevel(logging.DEBUG)

console_handler = logging.StreamHandler()
console_handler.setLevel(logging.INFO)

formatter: logging.Formatter = logging.Formatter(
    '%(asctime)s %(name)s %(levelname)s  %(message)s', datefmt='%Y-%m-%d %H:%M:%S'
)
file_handler.setFormatter(formatter)
console_handler.setFormatter(formatter)

logger = logging.getLogger(COMPONENT_NAME)
logger.setLevel(logging.DEBUG)
logger.addHandler(file_handler)
logger.addHandler(console_handler)


def main() -> int:
    """Main function for the dummy sanity script."""
    logger.info("Running sanity script for '%s' and region '%s' (Logs at '%s')", COMPONENT_NAME, AWS_REGION, LOG_FILE)

    # Simulate some checks
    logger.info("--> Performing dummy check 1 ... in region %s", AWS_REGION)
    logger.info("--> Dummy check 1 passed successfully!")
    
    logger.info("--> Performing dummy check 2 ... in region %s", AWS_REGION)
    logger.info("--> Dummy check 2 passed successfully!")

    return 0


if __name__ == "__main__":
    exit_code: int = main()
    logger.info("Sanity script for '%s' completed with exit code %d", COMPONENT_NAME, exit_code)
    sys.exit(exit_code)
