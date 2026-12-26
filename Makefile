.PHONY: check test lint-ansible lint-shell
check: test lint-ansible lint-shell

test:
	python3 -m unittest discover -s tests

lint-ansible:
	ANSIBLE_CONFIG=ansible/ansible.cfg ansible-lint

lint-shell:
	shellcheck -x -P SCRIPTDIR scripts/*.sh examples/k8s-readonly-access/*.sh
