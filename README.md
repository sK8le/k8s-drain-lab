# Обслуживание узла Kubernetes под нагрузкой

[![Node maintenance](https://github.com/sK8le/k8s-drain-lab/actions/workflows/drain.yml/badge.svg)](https://github.com/sK8le/k8s-drain-lab/actions/workflows/drain.yml)

Как вывести узел из эксплуатации, если обе реплики сервиса должны оставаться доступными? Стенд воспроизводит отказ Eviction API, добавляет третью реплику и повторяет drain с исходным PodDisruptionBudget. Клиент внутри кластера всё это время обращается к Service.

## Воспроизведение

Нужны Linux amd64, Docker, Bash, Python 3.10+, [kind 0.33.0](https://kind.sigs.k8s.io/docs/user/quick-start/) и kubectl 1.36.4. В GitHub Actions эксперимент запускается кнопкой **Run workflow**. Локально из корня проекта выполните

```bash
bash run.sh
cat artifacts/summary.json
```

Скрипт создаёт временный кластер с отдельным kubeconfig и удаляет его при выходе. У клиента своя точка размещения на control plane. Три worker-узла позволяют расположить реплики на разных хостах по правилу обязательной anti-affinity.

| Этап | Что проверяет скрипт |
|---|---|
| blocked | У двух готовых реплик при `minAvailable: 2` нет запаса. Первая попытка drain должна вернуть именно ошибку бюджета. |
| scale | На свободном узле стартует третья реплика. Контроллер PDB разрешает одно выселение. |
| drain | После выселения две реплики обслуживают запросы. Для замены на оставшихся узлах нет места из-за anti-affinity. |
| restore | После uncordon третья реплика становится Ready. Затем число реплик возвращается к двум. |

## Как читать эксперимент

Скачайте `drain-evidence` в [GitHub Actions](https://github.com/sK8le/k8s-drain-lab/actions). В `eviction.log` находится причина блокировки, в `after-drain.txt` — размещение Pod. Файл `requests.jsonl` содержит отдельные запросы, а `summary.json` — количество ошибок, имена ответивших Pod и p95 по этапам. Ошибка запроса или пропущенный этап проваливает проверку. Прогрев исключён из расчётов.

Клиент открывает новое соединение через 200 мс после каждого ответа. Пауза preStop даёт время обновить маршрутизацию. Успешная выборка не гарантирует непрерывную доступность между измерениями. Все узлы kind делят один хост.

**Вопрос для разбора.** Почему после drain одна реплика Pending, хотя сам drain успешен? Выселение завершено, а планировщику нужен третий доступный узел. При двух worker-узлах сначала пришлось бы добавить ёмкость. PDB ограничивает добровольные выселения через Eviction API и не защищает от физической потери узла.

[Документация Kubernetes по drain](https://kubernetes.io/docs/tasks/administer-cluster/safely-drain-node/) · [Бюджет прерываний](https://kubernetes.io/docs/tasks/run-application/configure-pdb/)

Учебный проект подготовлен с помощью OpenAI Codex.
