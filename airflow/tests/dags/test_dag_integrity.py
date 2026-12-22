from pathlib import Path

import pytest
from airflow.dag_processing.dagbag import DagBag

DAGS_FOLDER = Path(__file__).resolve().parents[2] / "dags"

DAG_BAG = DagBag(dag_folder=str(DAGS_FOLDER), safe_mode=False)


def test_no_import_errors():
    assert not DAG_BAG.import_errors, f"DAG import errors: {DAG_BAG.import_errors}"


def test_at_least_one_dag():
    assert DAG_BAG.dags, f"No DAGs found in {DAGS_FOLDER}"


@pytest.mark.parametrize("dag_id", sorted(DAG_BAG.dags))
class TestHouseRules:
    def test_has_real_owner(self, dag_id):
        owner = DAG_BAG.dags[dag_id].default_args.get("owner")
        assert owner and owner != "airflow", f"{dag_id}: set an owner in default_args"

    def test_has_tags(self, dag_id):
        assert DAG_BAG.dags[dag_id].tags, f"{dag_id}: add at least one tag"

    def test_catchup_is_off(self, dag_id):
        assert DAG_BAG.dags[dag_id].catchup is False, f"{dag_id}: set catchup=False"

    def test_retries_are_set(self, dag_id):
        retries = DAG_BAG.dags[dag_id].default_args.get("retries", 0)
        assert retries >= 1, f"{dag_id}: set retries of at least 1 in default_args"

    def test_has_description(self, dag_id):
        description = DAG_BAG.dags[dag_id].description
        assert description and description.strip(), f"{dag_id}: add a description"
