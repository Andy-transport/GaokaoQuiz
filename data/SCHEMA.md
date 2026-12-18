# 题库数据格式（所有采集子代理统一遵守）
每个文件是一个 JSON 对象: {"questions":[...], "knowledge":[...], "papers":[...]}
question 字段:
- id: 唯一字符串, 如 real-math-2025-g2-03 / mock-geo-01
- subject: chinese|math|english|physics|chemistry|geography
- kind: real|mock
- year: 2024|2025|2026|null(mock为null)
- paper: 试卷名(真题必填,核实后的确切名) / mock填"原创模拟"
- number: 题号字符串(真题必填) / mock填序号
- type: single|multiple|fill|subjective
- material: 阅读材料/题组共同材料, 无则 ""
- stem: 题干(公式用 $...$ TeX子集: \frac{}{} \sqrt{} ^{} _{} \alpha等 \vec{} \sum \int \times \cdot \leq \geq \neq \pi \infty \sin\cos\tan\ln\log ; 化学式用 $H_2SO_4$ $Fe^{3+}$ $2H_2+O_2=2H_2O$ 形式)
- options: ["A选项文本",...] 无选项填 []
- answerIndex: 单选为整数下标; 多选为下标数组; 填空/主观为 null
- answerText: 填空答案/主观参考要点; 选择题填正确答案字母如 "B" 或 "AC"
- explanation: 自写解析
- knowledge: 知识点标签数组(至少1个, 用知识点目录中的名称)
- difficulty: 1-5
- figureNote: 图表重绘说明, 无则 ""; 图依赖且无法重绘的题不要收录, 列入审计残留
- source: 答案核对来源简述(真题必填)
knowledge 字段: {"subject":..., "category":"大类", "points":["知识点1",...]}
papers 字段(审计): {"subject":..., "year":..., "paper":..., "totalQuestions":试卷总题数(按小题计,注明口径), "included":已收录数, "residuals":["题号:原因",...], "source":"核对来源"}
