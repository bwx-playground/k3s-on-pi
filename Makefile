.PHONY: check test test-vm lint-ansible lint-shell
check: test lint-ansible lint-shell

test:
	python3 -m unittest discover -s tests

# Not part of check: it creates a virtual machine and needs Lima.
test-vm:
	tests/vm.sh

lint-ansible:
	ANSIBLE_CONFIG=ansible/ansible.cfg ansible-lint

lint-shell:
	shellcheck -x -P SCRIPTDIR scripts/*.sh scripts/on-pi/*.sh tests/*.sh examples/k8s-readonly-access/*.sh
